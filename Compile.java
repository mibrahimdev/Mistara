import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.PrintStream;
import java.net.StandardProtocolFamily;
import java.net.UnixDomainSocketAddress;
import java.nio.channels.Channels;
import java.nio.channels.ServerSocketChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.FileTime;
import java.util.Comparator;
import java.util.List;
import java.util.Scanner;
import java.util.Set;
import java.util.TreeSet;
import org.jetbrains.kotlin.cli.common.ExitCode;
import org.jetbrains.kotlin.cli.jvm.K2JVMCompiler;
import org.jetbrains.org.objectweb.asm.ClassReader;
import org.jetbrains.org.objectweb.asm.Opcodes;
import org.jetbrains.org.objectweb.asm.Type;
import org.jetbrains.org.objectweb.asm.tree.ClassNode;
import org.jetbrains.org.objectweb.asm.tree.MethodNode;

/**
 * Keeps the Kotlin compiler warm for Mistara, and compiles the files of an edit without Gradle. Quick.swift starts it and
 * writes the requests. It ends after ten minutes without work.
 *
 * A request is the path of a file: the classes that Gradle made of the module, then the files ("package/Name.kt", with tabs
 * between them), then one compiler argument on each line. The answer starts with OK, CHANGED or ERROR.
 */
class Compile {
    private static volatile long last = System.nanoTime();

    public static void main(String[] args) throws IOException {
        System.setProperty("java.awt.headless", "true");
        // the compiler keeps what it read of the libraries for the next request
        System.setProperty("kotlin.environment.keepalive", "true");
        var socket = Path.of(args[0]);
        Files.deleteIfExists(socket);
        var server = ServerSocketChannel.open(StandardProtocolFamily.UNIX).bind(UnixDomainSocketAddress.of(socket));
        var idle = new Thread(() -> {
            while (System.nanoTime() - last < 600e9) {
                try { Thread.sleep(5000); } catch (InterruptedException e) { break; }
            }
            // a newer server may own the name by now: then its file stays
            System.exit(0);
        });
        idle.setDaemon(true);
        idle.start();
        while (true) {
            try (var client = server.accept()) {
                last = System.nanoTime();
                var in = new Scanner(Channels.newInputStream(client), "UTF-8");
                String answer;
                try { answer = compile(Path.of(in.nextLine())); } catch (Exception | LinkageError e) { answer = "ERROR\n" + e; }
                last = System.nanoTime();
                Channels.newOutputStream(client).write(answer.getBytes("UTF-8"));
            } catch (IOException e) {
                // the one who asked did not wait for the answer
            }
        }
    }

    private static String compile(Path request) throws IOException {
        var lines = Files.readAllLines(request);
        var arguments = lines.subList(2, lines.size());
        var text = new ByteArrayOutputStream();
        var code = new K2JVMCompiler().exec(new PrintStream(text, true, "UTF-8"), arguments.toArray(String[]::new));
        if (code != ExitCode.OK) return "ERROR\n" + text.toString("UTF-8");
        if (lines.get(0).isEmpty() || lines.get(1).isEmpty()) return "OK";
        var made = Path.of(arguments.get(arguments.indexOf("-d") + 1));
        for (var file : lines.get(1).split("\t")) {
            var why = changed(Path.of(lines.get(0)), made, Path.of(file), Files.getLastModifiedTime(request.resolveSibling("files.json")));
            if (why != null) return "CHANGED\n" + why;
        }
        return "OK";
    }

    /** What other files could see of this file and is not the same any more. Then they need a new compile too. */
    private static String changed(Path old, Path made, Path file, FileTime learned) throws IOException {
        var folder = file.getParent() == null ? Path.of("") : file.getParent();
        if (!Files.isDirectory(old.resolve(folder))) return file + " has no classes from Gradle";
        List<Path> all;
        try (var list = Files.list(old.resolve(folder))) { all = list.filter(p -> p.toString().endsWith(".class")).toList(); }
        var found = false;
        for (var path : all) {
            var before = read(path);
            if (!file.getFileName().toString().equals(before.sourceFile)) continue;
            found = true;
            // then nobody knows what the files that use it were compiled with
            if (Files.getLastModifiedTime(path).compareTo(learned) > 0) return before.name + " is from a later run of Gradle";
            // a class inside a function, and what Compose makes of lambdas, belong to this file alone
            if (before.outerClass != null || before.name.contains("ComposableSingletons$")) continue;
            var now = made.resolve(folder).resolve(path.getFileName().toString());
            if (!Files.exists(now)) return before.name + " is gone";
            var after = read(now);
            if (!head(before).equals(head(after))) return before.name + " has another type";
            var inline = inline(before);
            if (inline != null) return before.name + ": other files hold copies of the inline " + inline;
            var gone = members(before);
            gone.removeAll(members(after));
            if (!gone.isEmpty()) return before.name + ": " + gone.iterator().next();
            var added = members(after);
            added.removeAll(members(before));
            for (var member : added) if (member.startsWith("abstract ")) return before.name + ": " + member;
        }
        return found ? null : file + " has no classes from Gradle";
    }

    private static ClassNode read(Path path) throws IOException {
        var node = new ClassNode();
        new ClassReader(Files.readAllBytes(path)).accept(node, ClassReader.SKIP_FRAMES);
        return node;
    }

    /// The first function whose code the compiler copies to where it is used. It marks these with a variable of their name.
    private static String inline(ClassNode c) {
        for (var m : c.methods) {
            if ((m.access & Opcodes.ACC_PRIVATE) == 0 && m.localVariables != null && m.localVariables.stream().anyMatch(v -> v.name.equals("$i$f$" + m.name))) return m.name;
        }
        return null;
    }

    private static String head(ClassNode c) { return c.access + " " + c.superName + " " + c.interfaces; }

    private static Set<String> members(ClassNode c) {
        var out = new TreeSet<String>();
        // the value of a constant is copied into the files that use it
        for (var f : c.fields) if ((f.access & Opcodes.ACC_PRIVATE) == 0) out.add(f.access + " " + f.name + " " + f.desc + " = " + f.value);
        for (var m : c.methods) {
            if ((m.access & Opcodes.ACC_PRIVATE) == 0) out.add(((m.access & Opcodes.ACC_ABSTRACT) != 0 ? "abstract " : "") + m.access + " " + m.name + m.desc + names(m));
        }
        return out;
    }

    /// The names of the parameters: with two of one type, a call by name depends on their order.
    private static String names(MethodNode m) {
        var size = (Type.getArgumentsAndReturnSizes(m.desc) >> 2) - ((m.access & Opcodes.ACC_STATIC) != 0 ? 1 : 0);
        if (m.localVariables == null) return "";
        return m.localVariables.stream().filter(v -> v.index < size && m.instructions.indexOf(v.start) == 0)
            .sorted(Comparator.comparingInt(v -> v.index)).map(v -> v.name).toList().toString();
    }
}
