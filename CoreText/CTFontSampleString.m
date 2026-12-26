// Sample texts for fonts and languages. None of these functions is documented (SPI).
#import <CoreText/CTFont.h>
#import "CTFontSPI.h"
#import "KTCoreTextInternal.h"
#import <Foundation/Foundation.h>

#define DIGITS "\n1234567890"
#define LATIN "ABCDEFGHIJKLMNOPQRSTUVWXYZ\nabcdefghijklmnopqrstuvwxyz" DIGITS
#define NORDIC "ABCDEFGHIJKLMNOPQRSTUVWXYZÆØÅ\nabcdefghijklmnopqrstuvwxyzæøå" DIGITS
#define SWEDISH "ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ\nabcdefghijklmnopqrstuvwxyzåäö" DIGITS
#define CZECH "AÁÄBCČDĎEÉFGHCHIÍJKLĹĽMNŇOÓÔPQRŔSŠTŤUÚVWXYÝZŽ\naáäbcčdďeéfghchiíjklĺľmnňoóôpqrŕsštťuúvwxyýzž" DIGITS
#define ARABIC "ءآأؤإئابةتثجحخ\nذرزسشصضطظ\nغفقكلمنهويى\n١٢٣٤٥٦٧٨٩٠"
#define HEBREW "אבגדהוזחטיכל\nמנסעפצקרשת\nףךץןם" DIGITS
#define SIMPLIFIED "汉语字体书写\n一二三四五六七八九十\nAaBbCc" DIGITS
#define TRADITIONAL "漢語字體我們\n一二三四五六七八九十\nAaBbCc" DIGITS

// The letters of a language: a short and a full sample. A font supports the language if it has the characters of the
// first line of the full one, and the other ones the language needs that the samples of macOS leave out.
struct SampleText {
    NSString *language; // empty for symbols
    const char *shortText;
    const char *fullText;
    const char *otherCharacters; // may be NULL
};

static const struct SampleText samples[] = {
    { @"en", "Aa", LATIN },
    { @"ca", "Aa", LATIN, "àçèéíïòóúü" },
    { @"fr", "Aa", LATIN, "àâçéèêëîïôûùüœ" },
    { @"id", "Aa", LATIN },
    { @"it", "Aa", LATIN, "àèéìòù" },
    { @"ms", "Aa", LATIN },
    { @"nl", "Aa", LATIN },
    { @"pt", "Aa", LATIN, "áâãàçéêíóôõú" },
    { @"da", "Aa", NORDIC },
    { @"nb", "Aa", NORDIC },
    { @"nn", "Aa", NORDIC },
    { @"no", "Aa", NORDIC },
    { @"fi", "Aa", SWEDISH },
    { @"sv", "Aa", SWEDISH },
    { @"cs", "Aa", CZECH },
    { @"hu", "Aa", CZECH },
    { @"sk", "Aa", CZECH },
    { @"de", "Aa", "ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÜẞ\nabcdefghijklmnopqrstuvwxyzäöüß" DIGITS },
    { @"es", "Aa", "ABCDEFGHIJKLMNÑOPQRSTUVWXYZ\nabcdefghijklmnñopqrstuvwxyz" DIGITS },
    { @"pl", "Aa", "AĄBCĆDEĘFGHIJKLŁMNŃOÓPQRSŚTUVWXYZŻŹ\naąbcćdeęfghijklłmńnoópqrsśtuvwxyzżź" DIGITS },
    { @"ro", "Aa", "AĂÂBCDEFGHIÎJKLMNOPQRSȘTȚUVWXYZ\naăâbcdefghiîjklmnopqrsștțuvwxyz" DIGITS },
    { @"tr", "Aa", "ABCÇDEFGĞHIİJKLMNOÖPQRSŞTUÜVWXYZ\nabcçdefgğhıijklmnoöpqrsştuüvwxyz" DIGITS },
    { @"vi", "Aa", "AĂÂBCDĐEÊGHIKLMNOÔƠPQRSTUƯVXY\naăâbcdđeêghiklmnoôơpqrstuưvxy" DIGITS },
    { @"el", "Ωω", "ΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩ\nαβγδεζηθικλμνξοπρστυφχψω" DIGITS, "άέήίόύώς" },
    { @"ru", "Бб", "АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ\nабвгдеёжзийклмнопрстуфхцчшщъыьэюя" DIGITS },
    { @"sr", "Бб", "АБВГДЂЕЖЗИЈКЛЉМНЊОПРСТЋУФХЦЧЏШ\nабвгдђежзијклљмнњопрстћуфхцчџш" DIGITS },
    { @"uk", "Бб", "АБВГҐДЕЄЖЗИІЇЙКЛМНОПРСТУФХЦЧШЩЬЮЯ\nабвгґдеєжзиіїйклмнопрстуфхцчшщьюя" DIGITS },
};

// Scripts of which most fonts have none, in the order in which the language a font is made for is looked for: Korean,
// Chinese and Japanese fonts have characters of the others too, but not the first lines of those before them.
static const struct SampleText scriptSamples[] = {
    { @"ko", "동", "가나다라마바사아자차카타파하\n동서남북\nAaBbCc" DIGITS },
    { @"zh-Hans", "汉", SIMPLIFIED },
    { @"ja", "あ", "あいうえおかきくけこ働畑\nアイウエオカキクケコ\n一二三四五六七八九十\nAaBbCc" DIGITS },
    { @"zh-Hant", "漢", TRADITIONAL, "ㄅㄆㄇㄈ" },
    { @"ar", "ع", ARABIC },
    { @"fa", "ع", "ابپتثجچحخدذ\nرزژسشصضطظعغ\nفقکگلمنوهی\n۱۲۳۴۵۶۷۸۹۰" },
    { @"ur", "ع", "ابپتٹثجچحخدڈذ\nرڑزژسشصضطظعغف\nقکگلمنوهھءیے\n۱۲۳۴۵۶۷۸۹۰" },
    { @"he", "א", HEBREW },
    { @"yi", "א", HEBREW },
    { @"th", "ก", "กขคฎฏญฐปฟ\n๑๒๓๔๕๖๗๘๙๐\nABCDEabcde" DIGITS },
    { @"lo", "ລ", "ກຂຄງຈສຊຍດ\n໑໒໓໔໕໖໗໘໙໐\nABCDEabcde" DIGITS },
    { @"hi", "क", "अआइईउऊऋएऐओऔ\nकखगघङचछजझञटठडढण\nतथदधनपफबभमयरलवशषसह\n१२३४५६७८९०" DIGITS },
    { @"bn", "ক", "অআইঈউঊঋএঐওঔ\nকখগঘঙচছজঝঞটঠডঢণ\nতথদধনপফবভমযরল\nশষসহ\n০১২৩৪৫৬৭৮৯" },
    { @"gu", "ક", "અઆઇઈઉઊઋએઐઓઔ\nકખગઘઙચછજઝઞટઠડઢણતથદધન\nપફબભમયરલળવશષસહ\n૦૧૨૩૪૫૬૭૮૯" DIGITS },
    { @"pa", "ਕ", "ਅਆਇਈਉਊਏਐਓਔ\nਕਖਗਘਙਚਛਜਝਞਟਠਡਢਣਤਥਦਧਨਪਫਬਭਮ\nਯਰਲਵਸ਼ਸਹ\n੦੧੨੩੪੫੬੭੮੯" DIGITS },
    { @"ta", "க", "அஆஈஉஊஎஏஐஒஓஔ\nகஙசஜஞடணதநனபமயரறலளழவஷஸஹ\n௧௨௩௪௫௬௭௮௯" DIGITS },
    { @"te", "క", "అఆఇఈఉఊఋఎఏఐఒఓఔ\nకఖగఘఙచఛజఝఞటఠడఢ\nణతథదధనపఫబభమయరఱ\nలళవశషసహ\n౦౧౨౩౪౫౬౭౮౯" },
    { @"kn", "ಕ", "ಅಆಇಈಉಊಋಎಏಐಒಓಔ\nಕಖಗಘಙಚಛಜಝಞಟಠಡಢ\nಣತಥದಧನಪಫಬಭಮಯರಱ\nಲಳವಶಷಸಹ\n೦೧೨೩೪೫೬೭೮೯" },
    { @"ml", "ക", "അആഇഈഉഊഋഎഏഐഒഓഔ\nകഖഗഘങചഛജഝഞടഠഡഢണത\nഥദധനപഫബഭമയരറലളഴ\nവശഷസഹ\n൦൧൨൩൪൫൬൭൮൯" },
    { @"or", "କ", "ଅଆଇଈଉଊଋଏଐଓଔ\nକଖଗଘଙଚଛଜଝଞଟଠ\nଡଢଣତଥଦଧନପଫବଭ\nମଯରଲଳଵଶଷସହ\n୦୧୨୩୪୫୬୭୮୯" },
    { @"si", "ක", "අආඇඈඉඊඋඌඍඑඒඓඔඕඖ\nකඛගඝඞඟචඡජඣඤඥටඨඩ\nඪණඬතථදධනඳපඵබභමඹයර\nලවශෂසහළෆ" DIGITS },
    { @"km", "ក", "កខគឃងចឆជឈញដ\nឋឌឍណតថទធនបផព\nភមយរលវសហឡអ\n០១២៣៤៥៦៧៨៩" },
    { @"my", "က", "ကခဂဃငစဆဇဈဉညဋဌဍ\nဎဏတထဒဓနပဖဗဘမယရ\nလဝသဟဠအ\n၀၁၂၃၄၅၆၇၈၉" },
    { @"bo", "ཀ", "ཀཁགངཅཆཇཉ\nཏཐདནཔཕབམཙཚཛཝ\nཞཟའཡརལཤསཧཨ\n༡༢༣༤༥༦༧༨༩༠" },
    { @"am", "በ", "ሀለሐመሠረሰሸቀበተቸኀነኘአ\nከኸወዐዘዠየደጀገጠጨጰጸፀፈፐ" DIGITS },
};

static const struct SampleText symbolSamples[] = {
    { @"", "😀", "😃😇😍😜😸🙈🐺🐰👽🐉\n💰🏡🎅🍪🍕🚀🚻💩📷📦" },
    { @"", "Φγ", "ΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩ\nαβγδεζηθικλμνξοπρσςτυφχψω\nμ∂∑∏π∫Ω√≈ƒΔ" },
};

#define COUNT(array) (sizeof(array) / sizeof(*(array)))

enum { kSampleFull = 0, kSampleShort = 1 }; // any other kind gives one character

static CFStringRef copyText(const struct SampleText *sample, int kind)
{
    NSString *text = [NSString stringWithUTF8String: kind == kSampleFull ? sample->fullText : sample->shortText];
    if (kind != kSampleFull && kind != kSampleShort)
        text = [text substringWithRange: [text rangeOfComposedCharacterSequenceAtIndex: 0]];
    return (CFStringRef) [text copy];
}

NSString *CTLanguageCode(NSString *language)
{
    language = [language stringByReplacingOccurrencesOfString: @"_" withString: @"-"];
    NSString *code = [[language componentsSeparatedByString: @"-"] objectAtIndex: 0];
    if ([code caseInsensitiveCompare: @"zh"] == NSOrderedSame) {
        BOOL simplified = [language rangeOfString: @"-Hans" options: NSCaseInsensitiveSearch].location != NSNotFound, traditional = NO;
        for (NSString *mark in [NSArray arrayWithObjects: @"-Hant", @"-TW", @"-HK", @"-MO", nil])
            traditional |= [language rangeOfString: mark options: NSCaseInsensitiveSearch].location != NSNotFound;
        code = traditional && !simplified ? @"zh-Hant" : @"zh-Hans";
    }
    return code;
}

static const struct SampleText *sampleForLanguage(NSString *language)
{
    NSString *code = CTLanguageCode(language);
    for (size_t i = 0; i < COUNT(samples); i++) {
        if ([code caseInsensitiveCompare: samples[i].language] == NSOrderedSame)
            return &samples[i];
    }
    for (size_t i = 0; i < COUNT(scriptSamples); i++) {
        if ([code caseInsensitiveCompare: scriptSamples[i].language] == NSOrderedSame)
            return &scriptSamples[i];
    }
    return NULL;
}

static BOOL hasCharacters(CTFontRef font, NSString *text)
{
    NSUInteger length = [text length];
    UniChar characters[length];
    CGGlyph glyphs[length];
    [text getCharacters: characters range: NSMakeRange(0, length)];
    return CTFontGetGlyphsForCharacters(font, characters, glyphs, length);
}

static BOOL supports(CTFontRef font, const struct SampleText *sample)
{
    NSString *text = [NSString stringWithUTF8String: sample->fullText];
    if (!hasCharacters(font, [[text componentsSeparatedByString: @"\n"] objectAtIndex: 0]))
        return NO;
    return sample->otherCharacters == NULL || hasCharacters(font, [NSString stringWithUTF8String: sample->otherCharacters]);
}

// The language a font is made for. Fonts for Greek are general ones, even if they have another script too.
static const struct SampleText *mainSample(CTFontRef font)
{
    BOOL latin = supports(font, &samples[0]);
    if (!latin || !supports(font, sampleForLanguage(@"el"))) {
        for (size_t i = 0; i < COUNT(scriptSamples); i++) {
            if (supports(font, &scriptSamples[i]))
                return &scriptSamples[i];
        }
    }
    if (latin)
        return &samples[0];
    for (size_t i = 0; i < COUNT(symbolSamples); i++) {
        if (supports(font, &symbolSamples[i]))
            return &symbolSamples[i];
    }
    return NULL;
}

// Evidence: black-box observation on macOS 26.7.3 (tier 2), by calls of the two names. NULL stands for English; a
// language without a sample and a kind other than 0 to 2 give an empty string.
// Differences: the full samples of Chinese, Japanese and Korean are other texts, those of a few scripts leave out rare
// letters and punctuation, and some languages with a sample on macOS (such as Croatian, Welsh and Hawaiian) have none.
// macOS has no short samples of Persian and no single character of Spanish, Finnish and Swedish, and its Romanian samples
// and its Turkish character have a Cyrillic A (U+0410); here these are like those of the related languages.
// Test: tests/coretext-sample-strings.m
CFStringRef CTCopySampleStringForLanguage(CFStringRef language, int kind)
{
    const struct SampleText *sample = language == NULL ? &samples[0] : sampleForLanguage((NSString *) language);
    if (sample == NULL || kind < 0 || kind > 2)
        return CFSTR("");
    return copyText(sample, kind);
}

// Evidence: as above, with 14 fonts. The sample is that of the first of the languages that the font supports, else that
// of the language the font is made for; *actualLanguage is that language, and empty for a font of symbols.
// QUIRK: a list of just "en" counts as no list, so a Japanese font gives a Japanese sample for it, but an English one for
// "en-US". Any kind other than 0 and 1 gives one character. A NULL font gives NULL.
// GUESS: what a font supports and what it is made for is read from its characters. macOS does not choose by the font's own
// sample text (kCTFontSampleTextNameKey).
// Differences: for a general font that supports none of the languages, *actualLanguage is "ca" or "af" on macOS, "en"
// here, and the text for "af" is "Ll" there, "Aa" here. For Chinese it can be "zh", "zho" or "yue" there, and is
// "zh-Hans" or "zh-Hant" here. PingFang answers in Chinese for Latin languages there, and with "Aa" or "Ll" for lists with
// Japanese. For a kind above 2 or below 0 a symbol font has another character there. A font for all of Chinese, Japanese
// and Korean gives Korean here. A symbol font without a sample here gives its first characters.
// Test: tests/coretext-sample-strings.m
CFStringRef CTFontCopySampleStringWithLanguages(CTFontRef font, int kind, CFArrayRef languages, CFStringRef *actualLanguage)
{
    if (font == NULL)
        return NULL;
    NSArray *list = (NSArray *) languages;
    const struct SampleText *found = NULL;
    if (!([list count] == 1 && [[list objectAtIndex: 0] isEqual: @"en"])) {
        for (NSString *language in list) {
            const struct SampleText *sample = [language isKindOfClass: [NSString class]] ? sampleForLanguage(language) : NULL;
            if (sample != NULL && supports(font, sample)) {
                found = sample;
                break;
            }
        }
    }
    if (found == NULL)
        found = mainSample(font);
    if (actualLanguage != NULL)
        *actualLanguage = found == NULL ? CFSTR("") : (CFStringRef) found->language;
    if (found != NULL)
        return copyText(found, kind);

    NSMutableString *text = [NSMutableString string];
    NSUInteger wanted = kind == kSampleFull ? 40 : kind == kSampleShort ? 2 : 1;
    CFCharacterSetRef characters = CTFontCopyCharacterSet(font);
    for (UTF32Char c = '!'; characters != NULL && c < 0x20000 && wanted > 0; c++) {
        if (!CFCharacterSetIsLongCharacterMember(characters, c) || (c >= 0x7f && c <= 0xa0))
            continue;
        UniChar units[2];
        CFStringAppendCharacters((CFMutableStringRef) text, units,
                                 CFStringGetSurrogatePairForLongCharacter(c, units) ? 2 : (units[0] = (UniChar) c, 1));
        wanted--;
    }
    if (characters != NULL)
        CFRelease(characters);
    return (CFStringRef) [text copy];
}

// Evidence: black-box observation on macOS 26.7.3 (tier 2): the sample of CTFontCopySampleStringWithLanguages, as an array
// of lines that are arrays of characters. GUESS: a letter with its combining marks is one character. Test: tests/coretext-font-book-names.m
CFArrayRef CTFontCopySampleLettersWithLanguages(CTFontRef font, int kind, CFArrayRef languages)
{
    NSString *text = [(NSString *) CTFontCopySampleStringWithLanguages(font, kind, languages, NULL) autorelease];
    if (text == nil)
        return NULL;
    NSMutableArray *lines = [[NSMutableArray alloc] init];
    for (NSString *line in [text componentsSeparatedByString: @"\n"]) {
        NSMutableArray *letters = [NSMutableArray array];
        for (NSUInteger i = 0; i < [line length];) {
            NSRange range = [line rangeOfComposedCharacterSequenceAtIndex: i];
            [letters addObject: [line substringWithRange: range]];
            i = NSMaxRange(range);
        }
        [lines addObject: letters];
    }
    return (CFArrayRef) lines;
}
