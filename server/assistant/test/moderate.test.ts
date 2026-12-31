import { describe, expect, it } from "vitest";
import { cleanText, hasBadWords, refusal } from "../src/moderate";

// What a comment may say (docs/assistant.md §12).

describe("the words", () => {
  it.each(["Иди нахуй", "хуйня полная", "СУУУУКА", "х*й", "f*ck", "отъебись", "выебал все нервы", "поебать", "разъёб", "съебался", "долбоёб", "ебаный босс", "заебал этот трофей", "пиздец как сложно", "xуй", "бля", "п и з д а", "муда́к", "fuck this boss", "F.U.C.K", "sh1t", "motherfucker", "nigger", "you retards", "блядь"])(
    "refuses %s",
    (text) => expect(hasBadWords(text)).toBe(true),
  );

  it.each([
    "Подстрахуйся сохранением", "Небо, хлеб и учебник", "Употребляйте зелья почаще", "Требуется 40 часов", "мудрый совет", "рубль", "оскорблять не надо", "Хуан и Хулио",
    "Scunthorpe assassin class", "Moby Dickens", "Shiitake mushrooms", "Assassin's Creed", "Гребёте на лодке", "застрахуйте себя", "Сукно и сучок", "Бляха-муха", "ребёнок", "себя",
    "страхует", "Тебе нужен ключ", "Нигерия", "Колебания", "Команда", "мандарин", "Худший босс", "Dictionary", "Therapist quest", "grape", "skyrim",
    "The platinum took 41 hours", "Осторожно: глава 6 закрывает задания", "Хитбоксы, щит, блок", "Ебонитовый", "expert mode", "неё", "учёба", "вебы", "Dick Grayson is the best", "2*2", "Хачапури и Хачатурян", "сучков"])("lets through %s", (text) => expect(hasBadWords(text)).toBe(false));
});

describe("the text", () => {
  it("is kept without marks nobody sees and walls of lines", () => {
    expect(cleanText("  a\u202Eb\u200B  c \n\n\n\n d\u0000 ")).toBe("ab c\n\nd");
    // A joiner inside a word would hide it from the filter.
    expect(cleanText("ху\u200Dй fu\u200Cck")).toBe("хуй fuck");
    expect(cleanText("👨‍👩‍👧 ok")).toBe("👨‍👩‍👧 ok");
  });

  it.each([
    ["", "empty"], ["...", "empty"], ["a".repeat(501), "long"], [Array(14).fill("a").join("\n"), "long"],
    ["смотри https://x.y/z", "link"], ["youtube.com/abc", "link"], ["пишите t.me/abc", "link"], ["discord.gg", "link"], ["me@mail.ru", "link"], ["+7 (701) 123-45-67", "link"], ["8 701 123 45 67", "link"], ["87011234567", "link"], ["ex\u200Dample\u200C.com", "link"], ["fuck", "words"],
  ])("%j is refused as %s", (text, reason) => expect(refusal(cleanText(text))).toBe(reason));

  it.each(["Глава 6.Потом босс", "41 час, 3.5 из 5", "30-12-4 трофеев", "v1.02", "🔥", "100 000 000 очков", "Коды 1 2 3 4 5 6 7 8 9 0"])("%j passes", (text) => expect(refusal(text)).toBeUndefined());
});
