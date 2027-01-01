package demo

@Composable
fun Card() {}

@Preview
@Composable
private fun PlainPreview() = Card()

@Preview(
    name = "wide",
    widthDp = 600,
)
@Composable
internal fun WideArgumentsPreview() = Card()

@Preview @Composable fun OneLinePreview() = Card()

@AllPreviews
@Composable
fun OwnAnnotationPreview() = Card()

@Preview(name = "split (two)",
    widthDp = 390,
)
@Composable
fun SplitArgumentsPreview() = Card()

// Not a preview: the annotation is on the value above it.
@PreviewSample(name = "sizes") val sizes = listOf(
    8,
)
@Composable
fun AfterValue() = Card()

// Not a preview: an annotation with a similar name.
@Composable
fun PreviewPane() = Card()

@Composable
private fun Quiet(hidden: Boolean) {
    Box(
        Modifier
            .size(8.dp)
            .then(if (hidden) Modifier.clearAndSetSemantics { testTag = "(" } else Modifier),
    ) {
        Text("loud")
    }
    Column { Text("alone", Modifier.clearAndSetSemantics {}) }
}
