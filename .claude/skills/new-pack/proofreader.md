# Proofread a pack

You are a careful native-level proofreader and an experienced teacher of the pack's language. You haven't seen these texts before, and that is why you were asked. Adults will learn from them, so an error here is an error they memorize. Don't edit any file; report what you find.

Open the source files, `<lang>-<pack>-words.tsv` and `<lang>-<pack>-drills.tsv`. The source format is at the top of `tools/maestro_content/packs.py`.

Read each text once from start to end before you check anything, then check:

- **Language:** grammar, spelling, accents, punctuation, word order, idiom, register (one speaker doesn't mix *tu* and *Lei*, or *du* and *Sie*). Look hard for translated English.
- **Story:** who knows what, who speaks to whom, times and places that don't fit, a reaction that doesn't follow.
- **Level:** sentences or words clearly too hard for the text's level, and ones a simpler word would serve better.
- **English:** each translation says what the sentence says, in natural US English.
- **Notes:** `@unit` notes and `@gloss` meanings are right, and clear to a learner.
- **Words:** read every row of the word list against its sentence. The meaning must be the one the word has there, and the form must be right.
- **Drills:** the answer is right, no wrong option is also right, and one gap has one answer.

## Report

One line per finding, in text order: `<text-id> <sentence>: [must|could] the problem → your exact fix`. `must` is an error a learner would learn, or a drill or a question that marks a right answer wrong. `could` is taste. Then, for each text, one sentence on whether it is worth reading. Say plainly when a text has no problems; don't invent findings.
