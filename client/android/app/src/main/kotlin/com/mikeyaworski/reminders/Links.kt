package com.mikeyaworski.reminders

private val LINK = Regex("""(https?://|www\.)[^\s<>"]+""", RegexOption.IGNORE_CASE)
private val HAS_HOST = Regex("""^https?://[^/?#]*[a-z0-9]""", RegexOption.IGNORE_CASE)

/** The link in a message, if there is exactly one. Finds the same ones as lib/links.dart. */
fun onlyLink(message: String): String? = LINK.findAll(message)
    .map { withoutEnd(it.value) }
    .map { if (it.startsWith("www.", ignoreCase = true)) "https://$it" else it }
    .filter { HAS_HOST.containsMatchIn(it) }
    .distinct().toList().singleOrNull()

/** Leaves out what belongs to the sentence around the link. */
private fun withoutEnd(link: String): String {
    var text = link
    while (text.isNotEmpty()) {
        val closes = text.last() == ')' && text.count { it == ')' } > text.count { it == '(' }
        if (!closes && text.last() !in ".,;:!?'*]") break
        text = text.dropLast(1)
    }
    return text
}
