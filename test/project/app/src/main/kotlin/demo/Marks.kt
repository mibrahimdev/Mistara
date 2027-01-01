package demo

@Preview(name = "light")
@Preview(name = "dark", uiMode = 32)
annotation class ThemePreviews

@ThemePreviews
@Preview(fontScale = 2f)
annotation class AllPreviews
