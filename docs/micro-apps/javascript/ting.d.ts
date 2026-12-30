// Types of the `ting` object that Ting gives to `run` of a JavaScript micro-app (ting.app/1).
//
// For completion in an editor, keep this file next to the script and write above `run`:
//
//     /** @param {import("./ting").Ting} ting */
//
// Ting ignores .d.ts files in the micro-apps folder.

export interface Language {
    /** Such as "en" or "zh-Hant". */
    code: string
    name: string
}

export interface TranslateArguments {
    text: string
    /** Detected when omitted. */
    from?: string
}

export interface Lingva {
    /** Permission `lingva:translate`. Into one language: the translation. */
    translate(args: TranslateArguments & { to: string }): Promise<string>
    /** Into every language of Lingva: the translations by language code. */
    translate(args: TranslateArguments): Promise<Record<string, string>>
    /** Permission `lingva:languages`. The languages of Settings › Lingva, in their order. */
    languages(): Promise<Language[]>
}

export interface Clipboard {
    /** Permission `clipboard.read`. Empty when the clipboard has no text. */
    read(): Promise<string>
    /** Permission `clipboard.write`. Shows no message. */
    write(text: string): Promise<void>
}

export interface AskOptions {
    title: string
    default?: string
    placeholder?: string
    /** Default: false. */
    multiline?: boolean
    /** Default: true. An empty answer is refused in the panel. */
    required?: boolean
}

export interface ChooseItem<Value> {
    title: string
    subtitle?: string
    /** Given back as it is; Ting never sees it. */
    value: Value
}

export interface ShowOptions {
    text: string
    /** Default: "markdown". */
    style?: "text" | "markdown" | "code" | "console"
}

export interface NotifyOptions {
    message: string
    /** Default: the name of the micro-app. */
    title?: string
}

/** What a failed call throws. */
export interface TingError extends Error {
    name: "TingError"
    code: "permission_denied" | "invalid_argument" | "limit_exceeded" | "unavailable" | "failed"
}

export interface Ting {
    /** The same calls by name, as in a `call` step of a YAML micro-app. */
    call(name: "lingva:translate", args: TranslateArguments & { to: string }): Promise<string>
    call(name: "lingva:translate", args: TranslateArguments): Promise<Record<string, string>>
    call(name: "lingva:languages"): Promise<Language[]>

    readonly lingva: Lingva
    readonly clipboard: Clipboard

    /** Asks for text. Esc stops the micro-app, so there is no answer for "cancelled". */
    ask(question: string | AskOptions): Promise<string>
    /** Shows a list to search and gives the `value` of the chosen item. Esc stops the micro-app. */
    choose<Value>(options: { title?: string, items: ChooseItem<Value>[] }): Promise<Value>
    /** Sets the result that Ting shows when `run` ends. The last call wins. A string is Markdown. */
    show(result: string | ShowOptions): Promise<void>
    /** Permission `notify`. */
    notify(notification: string | NotifyOptions): Promise<void>
}
