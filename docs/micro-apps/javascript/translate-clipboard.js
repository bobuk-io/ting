/*---
format: ting.app/1
name: Translate Clipboard
icon: globe
description: Translate the clipboard into all of Lingva's languages and copy the one you choose.
permissions:
  - clipboard.read
  - clipboard.write
  - lingva:translate
---*/

async function run(ting) {
    const text = await ting.clipboard.read()
    if (!text.trim()) {
        await ting.show("The clipboard has no text.")
        return
    }

    // Without `to`, Lingva translates into every language of Settings › Lingva.
    const translations = await ting.lingva.translate({ text })
    const chosen = await ting.choose({
        title: "Copy which translation?",
        items: Object.entries(translations).map(([language, translation]) => ({
            title: translation,
            subtitle: language,
            value: translation,
        })),
    })

    // The run ends without a message: the translation is ready to paste.
    await ting.clipboard.write(chosen)
}
