// What a comment may say (docs/assistant.md §12), checked before it is kept: App Review's 1.2 asks for a
// filter of what people post. Words are matched by their roots at a word's start, so "подстрахуй" and
// "Scunthorpe" pass; the rest is left to reports and the moderator.

export const TEXT = { max: 500, maxLines: 12 } as const;

export type Refusal = "empty" | "long" | "words" | "link";

/** The text as it is kept: no control or direction marks, no walls of empty lines. */
export function cleanText(text: string): string {
  return text
    .normalize("NFC")
    .replace(/\r\n?/g, "\n")
    // Everything invisible but the joiners emoji are made with.
    .replace(/[\u0000-\u0009\u000B-\u001F\u007F-\u009F\u00AD\u200B\u200E\u200F\u202A-\u202E\u2060-\u2069\uFEFF]/gu, (mark) => (mark === "\t" ? " " : ""))
    // Marks piled on a letter climb over the lines above.
    .replace(/(\p{M})\p{M}{2,}/gu, "$1")
    // The joiners hold an emoji together; inside a word they only hide it from the filter.
    .replace(/(?<![\p{Extended_Pictographic}\p{Emoji_Modifier}\uFE0F])\u200D|\u200C/gu, "")
    .replace(/[^\S\n]+/g, " ")
    .replace(/ ?\n ?/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}

/** Letters that look the same or are typed in place of others, for words written half in Latin. */
const TO_CYRILLIC: Record<string, string> = {
  a: "а", b: "в", c: "с", e: "е", h: "н", k: "к", m: "м", o: "о", p: "р", t: "т", x: "х", y: "у", u: "и", "0": "о", "3": "з", "6": "б", "@": "а", $: "с",
};
const TO_LATIN: Record<string, string> = {
  а: "a", в: "b", с: "c", е: "e", н: "h", к: "k", м: "m", о: "o", р: "p", т: "t", х: "x", у: "y", и: "u", "0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "@": "a", $: "s", "!": "i",
};

const PREFIX = "(?:на|по|за|от|ото|до|вы|у|об|о|про|при|пере|не|ни|под|подъ|разъ|съ|въ|объ|изъ|отъ|ис|рас|раз|с|в|а|и|недо|долбо|дол)?";

const RUSSIAN = [
  `${PREFIX}ху(?:й|и(?!т)|ю|я|е(?!л)|ев|ес)`,
  `${PREFIX}(?:пизд|пезд)`,
  `${PREFIX}(?:еб(?:$|а|у|ы|и|л|е|н|о|к|т|ш)|ьеб|ъеб)`,
  "бля(?:$|д|т|х|ть)",
  "манд(?:а|е|у|ой|авош)$",
  "муд(?:ак|ач|ил|озв|охаб)",
  "пидо?р|пидар|педик(?:$|и$|а$|у$|ов$|ом$|ам$)|педрил",
  "гандон|гондон",
  "залуп",
  "шлюх|шлюш",
  "(?:хач|чурк|хохл|жид|ниггер|нигер)(?:$|а$|и$|ы$|у$|ов$|ей$|ам$|ами$|ом$)",
  "(?:даун|дебил)(?:$|ы$|ов$|а$|у$|ам$)",
  "сучк[аиуео]й?$|сука$|суки$|сучар",
  "дроч[иеу](?!н)",
].map((root) => new RegExp(`^(?:${root})`, "u"));

/** Words the Russian roots would catch by mistake. */
const RUSSIAN_FINE = /^(?:веб(?!а(?:ть|л))|подеб(?:е|ош|ил)|бляха|ебург|ебонит|небез|небес|небо|небр|оебит|хуан|хулио|употреб|потреб|требу|себ|гребе|хлеб|учеб|небл|мудр|сукк|сукн)/u;

const ENGLISH = [
  "(?:mother)?fuc?k",
  "(?:bull|horse)?shit(?!ak|tim)",
  "cunt",
  "nigg(?:a|er)",
  "fag(?:$|s$|got)",
  "retard(?:$|s$|ed)",
  "whore",
  "slut",
  "bitch",
  "dickhead",
  "asshole",
  "kike$|kikes$|chink$|chinks$|spic$|spics$|trann(?:y|ies)",
  "rape(?:$|d$|s$)|rapist",
  "kys$",
].map((root) => new RegExp(`^(?:${root})`, "u"));

/** Three and more of a letter in a row are one: "суууука". */
const squeeze = (word: string) => word.replace(/(\p{L})\1{2,}/gu, "$1");
const mapped = (word: string, letters: Record<string, string>) => [...word].map((letter) => letters[letter] ?? letter).join("");

export function hasBadWords(text: string): boolean {
  // Without accents ("муда́к"); "й" is a letter, not one of them.
  const lower = text.toLowerCase().normalize("NFKD").replace(/и\u0306/gu, "й").replace(/\p{M}/gu, "");
  const words = lower.split(/[^\p{L}\p{N}@$*!]+/u).filter(Boolean);
  // "х у й", "f.u.c.k": single letters apart are read together.
  const spelled = [...lower.matchAll(/(?<![\p{L}\p{N}])\p{L}(?:[\s.,_*-]+\p{L}(?![\p{L}\p{N}])){2,}/gu)].map((match) => match[0].replace(/[^\p{L}]/gu, ""));
  // "f*ck": the star stands for a vowel.
  const starred = words.filter((word) => /\p{L}\*\p{L}/u.test(word)).flatMap((word) => ["у", "и", "е", "u", "i"].map((vowel) => word.replace(/\*+/g, vowel)));
  return [...words, ...spelled, ...starred].some((raw) => {
    const word = squeeze(raw.replace(/^[@$*!]+(?=\p{L}{4,})|[!*]+$/gu, ""));
    const cyrillic = mapped(word, TO_CYRILLIC);
    const isRussian = /\p{Script=Cyrillic}/u.test(word);
    if (isRussian && !RUSSIAN_FINE.test(cyrillic) && RUSSIAN.some((root) => root.test(cyrillic))) return true;
    if (!isRussian || /[a-z]/.test(word)) return ENGLISH.some((root) => root.test(mapped(word, TO_LATIN)));
    return false;
  });
}

const LINK = /(?:https?:\/\/|www\.)\S|(?<![\p{L}\p{N}])[\p{L}\p{N}-]+(?:\.[\p{L}\p{N}-]+)*\.(?:com|ru|net|org|gg|io|me|tv|kz|by|ua|su|рф|info|biz|shop|store|site|online|xyz|top|club|link|ly|app|dev|co|cc|to|pro)(?![\p{L}\p{N}])/iu;
const MAIL = /[^\s@]+@[^\s@]+\.[^\s@]{2,}/u;
/** A phone or a card: ten digits and more together, after a plus, or in a phone's groups. Points in a
 * game ("100 000 000") and codes digit by digit pass. */
const NUMBER = /\+\s?\d(?:[\s()-]{0,2}\d){8,}|(?<!\d)\d{10,}|(?<!\d)\(?\d{3}\)?[\s-]{1,2}\d{3}[\s-]\d{2}[\s-]?\d{2}(?!\d)/u;

/** Why a cleaned text is not taken, or undefined. */
export function refusal(text: string): Refusal | undefined {
  if (!/[\p{L}\p{N}\p{Extended_Pictographic}]/u.test(text)) return "empty";
  if ([...text].length > TEXT.max || text.split("\n").length > TEXT.maxLines) return "long";
  if (LINK.test(text) || MAIL.test(text) || NUMBER.test(text)) return "link";
  if (hasBadWords(text)) return "words";
  return undefined;
}
