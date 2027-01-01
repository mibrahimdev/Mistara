@file:Suppress("unused")
@file:JvmName("KindsOfPreviews")

package demo

@Preview
@Composable
fun TopPreview() = Card()

/* a comment with a brace } and
    @Preview
    @Composable
    fun CommentPreview() = Card()
*/
class Holder(val brace: Char = '{', val text: String = "}, ${if (true) "{" else "\"}"}", val make: () -> Unit = { println() }) : Any() {
    private val raw = """
        @Preview
        @Composable
        fun TextPreview() { "
    """"

    @Preview(name = "a class (one)")
    @Composable
    fun ClassPreview() = Card()

    object Inner {
        fun before() {
            if (true) { println("}") }
        }

        @AllPreviews
        @Composable
        private fun InnerPreview() = Card()
    }

    companion object {
        @Preview @Composable internal fun CompanionPreview() = Card()
    }

    inner class NeedsHolder {
        @Preview
        @Composable
        fun InnerClassPreview() = Card()
    }
}

class Marker

fun local() {
    @Preview
    @Composable
    fun LocalPreview() = Card()
}

class NeedsText(val text: String, val size: Int = 2) {
    @Preview
    @Composable
    fun NeedsTextPreview() = Card()
}

interface Face {
    @Preview
    @Composable
    fun FacePreview() = Card()
}

@Preview
@Composable
fun LastPreview() = Card()
