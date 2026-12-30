/**
 * mng.js — Mongolian romanization → Traditional Mongolian Unicode converter
 *
 * Usage (ES module):
 *   import { unicodemng } from './mng.js';
 *   unicodemng('mongGol-un');
 *
 * With <script type="module" src="mng.js"> it is also available as
 * window.unicodemng.
 *
 * The input is read once, left to right. At each position the longest match
 * wins, tried in this order: suffix (MNG_SUFFIXES), accented-letter alias
 * (MNG_ALIASES), letter (MNG_TABLE). Anything unknown is passed through
 * unchanged. To change the scheme, edit the tables; the code needs no change.
 */

/* ══════════════════════════════════════════════════════════════════
   Mongolian transliteration table
══════════════════════════════════════════════════════════════════ */
const MNG_TABLE = [
    // Vowels
    ['\u1820','a'],   // ᠠ
    ['\u1821','e'],   // ᠡ
    ['\u1822','i'],   // ᠢ
    ['\u1823','o'],   // ᠣ
    ['\u1824','u'],   // ᠤ
    ['\u1825','\u00f6'], // ᠥ ö
    ['\u1826','\u00fc'], // ᠦ ü
    ['\u1827','\u00ea'], // ᠧ ê
    // n-series
    ['\u1828','n'],   // ᠨ
    ['\u185b','ny'],  // ᡛ
    ['\u188f','N'],   // ᢏ
    ['\u1829','ng'],  // ᠩ
    // labials
    ['\u182a','b'],   // ᠪ
    ['\u182b','p'],   // ᠫ
    ['\u1893','ph'],  // ᢓ
    ['\u1839','f'],   // ᠹ
    ['\u182e','m'],   // ᠮ
    // dentals
    ['\u1832','t'],   // ᠲ
    ['\u1833','d'],   // ᠳ
    ['\u188c','T'],   // ᢌ
    ['\u188d','Th'],  // ᢍ
    ['\u188e','D'],   // ᢎ
    ['\u1890','t\u00b0'], // ᢐ t°
    ['\u1891','d\u00b0'], // ᢑ d°
    // sibilants
    ['\u1830','s'],   // ᠰ
    ['\u1831','sh'],  // ᠱ
    ['\u1894','S'],   // ᢔ
    // affricates
    ['\u1834','c'],   // ᠴ
    ['\u183c','C'],   // ᠼ
    ['\u1835','j'],   // ᠵ
    ['\u1896','J'],   // ᢖ
    ['\u1852','j\u00b0'], // ᡒ j°
    // z-series
    ['\u183d','z'],   // ᠽ
    ['\u185c','Z'],   // ᡜ
    // velars/uvulars
    ['\u183a','k'],   // ᠺ
    ['\u183b','kh'],  // ᠻ
    ['\u182c','q'],   // ᠬ
    ['\u182d','G'],   // ᠭ
    ['\u1889','g'],   // ᢉ
    // liquids
    ['\u182f','l'],   // ᠯ
    ['\u1840','lh'],  // ᡀ
    ['\u1837','r'],   // ᠷ
    ['\u1836','y'],   // ᠶ
    ['\u18a3','\u00fd'], // ᢣ ý
    ['\u1838','w'],   // ᠸ
    ['\u1838','v'],   // ᠸ
    ['\u183e','h'],   // ᠾ
    ['\u183f','z\u00b0'], // ᠿ z°
    ['\u1841','zh'],  // ᡁ
    ['\u1842','ch'],  // ᡂ
    // special
    ['\u1880','M'],   // ᢀ  (moved to the start of its word, see moveAnusvara)
    ['\u1881','H'],   // ᢁ
    // punctuation
    ['\u1800','@'],   // ᠀
    ['\u1802',';'],   // ᠂
    ['\u1803',','],   // ᠃
    ['\u1804',':'],   // ᠄
    ['\u1805','.'],   // ᠅
];

/* Accented letters accepted by the previous mng.js that the table does not
   define, written as their equivalent in the table's own romanization.
   Delete this list for strict table-only input. */
const MNG_ALIASES = [
    ['γ','G'], ['ɣ','G'],
    ['š','sh'], ['č','c'], ['ǰ','j'], ['x','q'],
    ['ñ','ny'], ['ṇ','N'],
    ['ṭh','Th'], ['ṭ','T'], ['ḍ','D'], ['ṱ','t°'], ['ḓ','d°'],
    ['ṣ','S'], ['ś','Th'],
    ['ẓ','Z'], ['ḥ','H'],
    ['ā','aa'], ['ī','ii'], ['Ī','ii'], ['ū','uu'],
];

/* MVS = U+180E Mongolian Vowel Separator */
const MVS = '\u180E';

const MNG_SUFFIXES = [
    // Ablative
    ['-aca',  MVS+'\u1821\u1834\u1821'],
    ['-ece',  MVS+'\u1821\u1834\u1821'],
    // Instrumental
    ['-iyar', MVS+'\u1822\u1836\u1820\u1837'],
    ['-iyer', MVS+'\u1822\u1836\u1821\u1837'],
    ['-bar',  MVS+'\u182A\u1820\u1837'],
    ['-ber',  MVS+'\u182A\u1821\u1837'],
    // Comitative
    ['-luga', MVS+'\u182F\u1824\u182D\u1820'],
    ['-lüge', MVS+'\u182F\u1826\u182D\u1821'],
    ['-lug-a',MVS+'\u182F\u1824\u182D'+MVS+'\u1820'],
    ['-luGa', MVS+'\u182F\u1824\u182D\u1820'],
    ['-luG-a',MVS+'\u182F\u1824\u182D'+MVS+'\u1820'],
    ['-luγa', MVS+'\u182F\u1824\u182D\u1820'],
    ['-luγ-a',MVS+'\u182F\u1824\u182D'+MVS+'\u1820'],
    ['-luɣa', MVS+'\u182F\u1824\u182D\u1820'],
    ['-luɣ-a',MVS+'\u182F\u1824\u182D'+MVS+'\u1820'],
    // Adjectival
    ['-tai',  MVS+'\u1832\u1820\u1822'],
    ['-tei',  MVS+'\u1832\u1821\u1822'],
    // Reflexive accusative
    ['-ban',  MVS+'\u182A\u1820\u1828'],
    ['-ben',  MVS+'\u182A\u1821\u1828'],
    // Dative-locative
    ['-tür',  MVS+'\u1832\u1826\u1837'],
    ['-tur',  MVS+'\u1832\u1824\u1837'],
    ['-dür',  MVS+'\u1833\u1826\u1837'],
    ['-dur',  MVS+'\u1833\u1824\u1837'],
    ['-tü',   MVS+'\u1832\u1826'],
    ['-tu',   MVS+'\u1832\u1824'],
    ['-dü',   MVS+'\u1833\u1826'],
    ['-du',   MVS+'\u1833\u1824'],
    // Genitive
    ['-yin',  MVS+'\u1836\u1822\u1828'],
    ['-in',   MVS+'\u1822\u1828'],
    ['-un',   MVS+'\u1824\u1828'],
    ['-ün',   MVS+'\u1824\u1828'],
    // Short vowel enclitics
    ['-a',    MVS+'\u1820'],
    ['-e',    MVS+'\u1821'],
    ['-i',    MVS+'\u1822'],
    ['-u',    MVS+'\u1824'],
    ['-ü',    MVS+'\u1824'],
];

/* ── Lookup ─────────────────────────────────────────────────────── */

const LETTERS = new Map(MNG_TABLE.map(([uni, rom]) => [rom, uni]));

/** Spell a table romanization (used for the aliases) in Mongolian. */
const spell = rom =>
    LETTERS.get(rom) ?? [...rom].map(ch => LETTERS.get(ch)).join('');

const LOOKUP = new Map([
    ...LETTERS,
    ...MNG_ALIASES.map(([alias, rom]) => [alias, spell(rom)]),
    ...MNG_SUFFIXES,
    [' - ', ' ~ '],   // spaced hyphen → tilde separator
    ['-', '\u202F'],  // any other hyphen → narrow no-break space, as before
].map(([rom, uni]) => [rom.normalize('NFC'), uni]));

/* One alternation, longest key first. */
const PATTERN = new RegExp(
    [...LOOKUP.keys()]
        .sort((a, b) => b.length - a.length)
        .map(key => key.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
        .join('|'),
    'gu'
);

/** ᢀ marks the whole word, so it goes to the front (phaM → ᢀᢓᠠ). */
const moveAnusvara = text =>
    text.replace(/[\u180B-\u180E\u1820-\u18AA]+/g, word =>
        word.includes('\u1880')
            ? '\u1880' + word.replaceAll('\u1880', '')
            : word);

/**
 * Convert romanized Mongolian to Traditional Mongolian Unicode.
 *
 * @param {string} input  Romanized Mongolian text
 * @returns {string}      Traditional Mongolian Unicode text
 */
export function unicodemng(input) {
    const text = String(input ?? '').normalize('NFC');
    return moveAnusvara(text.replace(PATTERN, key => LOOKUP.get(key)));
}

if (typeof window !== 'undefined') {
    window.unicodemng = unicodemng;
}