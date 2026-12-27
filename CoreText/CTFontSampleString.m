// Sample texts for fonts and languages. None of these functions is documented (SPI).
#import <CoreText/CTFont.h>
#import "CTFontSPI.h"
#import "KTCoreTextInternal.h"
#import <Foundation/Foundation.h>

// The letters of a language: a short and a full sample. A font supports the language if it has all of the full one but its
// last line: digits, or more symbols.
struct SampleText {
    NSString *language; // empty for symbols
    const char *shortText;
    const char *fullText;
};

// The next two tables are written by generate-sample-texts.c.
static const struct SampleText samples[] = {
    { @"en", "Aa", "AaBbCcDdEeFfGgHhIiJj\nKkLlMmNnOoPpQqRrSsTt\nUuVvWwXxYyZz\n0123456789" },
    { @"ca", "Aa", "AaÀàBbCcÇçDdEeÉéÈèFf\nGgHhIiÍíÏïJjKkLlMmNn\nOoÓóÒòPpQqRrSsTtUuÚú\nÜüVvWwXxYyZz\n0123456789" },
    { @"fr", "Aa", "AaÀàÂâÆæBbCcÇçDdEeÉé\nÈèÊêËëFfGgHhIiÎîÏïJj\nKkLlMmNnOoÔôŒœPpQqRr\nSsTtUuÙùÛûÜüVvWwXxYy\nZz\n0123456789" },
    { @"id", "Aa", "AaBbCcDdEeFfGgHhIiJj\nKkLlMmNnOoPpQqRrSsTt\nUuVvWwXxYyZz\n0123456789" },
    { @"it", "Aa", "AaÀàBbCcDdEeÉéÈèFfGg\nHhIiÌìJjKkLlMmNnOoÒò\nPpQqRrSsTtUuÙùVvWwXx\nYyZz\n0123456789" },
    { @"ms", "Aa", "AaBbCcDdEeFfGgHhIiJj\nKkLlMmNnOoPpQqRrSsTt\nUuVvWwXxYyZz\n0123456789" },
    { @"nl", "Aa", "AaÁáÄäBbCcDdEeÉéËëFf\nGgHhIiÍíÏïJjKkLlMmNn\nOoÓóÖöPpQqRrSsTtUuÚú\nÜüVvWwXxYyZz\n0123456789" },
    { @"pt", "Aa", "AaÁáÀàÂâÃãBbCcÇçDdEe\nÉéÊêFfGgHhIiÍíJjKkLl\nMmNnOoÓóÒòÔôÕõPpQqRr\nSsTtUuÚúVvWwXxYyZz\n0123456789" },
    { @"da", "Aa", "AaBbCcDdEeFfGgHhIiJj\nKkLlMmNnOoPpQqRrSsTt\nUuVvWwXxYyZzÆæØøÅå\n0123456789" },
    { @"nb", "Aa", "AaÀàBbCcDdEeÉéFfGgHh\nIiJjKkLlMmNnOoÓóÒòÔô\nPpQqRrSsTtUuVvWwXxYy\nZzÆæØøÅå\n0123456789" },
    { @"nn", "Aa", "AaÀàBbCcDdEeÉéFfGgHh\nIiJjKkLlMmNnOoÓóÒòÔô\nPpQqRrSsTtUuVvWwXxYy\nZzÆæØøÅå\n0123456789" },
    { @"no", "Aa", "AaÀàBbCcDdEeÉéFfGgHh\nIiJjKkLlMmNnOoÓóÒòÔô\nPpQqRrSsTtUuVvWwXxYy\nZzÆæØøÅå\n0123456789" },
    { @"fi", "Aa", "AaBbCcDdEeFfGgHhIiJj\nKkLlMmNnOoPpQqRrSsTt\nUuVvWwXxYyZzÅåÄäÖö\n0123456789" },
    { @"sv", "Aa", "AaÀàBbCcDdEeÉéFfGgHh\nIiJjKkLlMmNnOoPpQqRr\nSsTtUuVvWwXxYyZzÅåÄä\nÖö\n0123456789" },
    { @"cs", "Aa", "AaÁáBbCcČčDdĎďEeÉéĚě\nFfGgHhIiÍíJjKkLlMmNn\nŇňOoÓóPpQqRrŘřSsŠšTt\nŤťUuÚúŮůVvWwXxYyÝýZz\nŽž\n0123456789" },
    { @"hu", "Aa", "AaÁáBbCcDdEeÉéFfGgHh\nIiÍíJjKkLlMmNnOoÓóÖö\nŐőPpRrSsTtUuÚúÜüŰűVv\nZz\n0123456789" },
    { @"sk", "Aa", "AaÁáÄäBbCcČčDdĎďEeÉé\nFfGgHhIiÍíJjKkLlĹĺĽľ\nMmNnŇňOoÓóÔôPpQqRrŔŕ\nSsŠšTtŤťUuÚúVvWwXxYy\nÝýZzŽž\n0123456789" },
    { @"de", "Aa", "AaÄäBbCcDdEeFfGgHhIi\nJjKkLlMmNnOoÖöPpQqRr\nSsßTtUuÜüVvWwXxYyZz\n0123456789" },
    { @"es", "Aa", "AaÁáBbCcDdEeÉéFfGgHh\nIiÍíJjKkLlMmNnÑñOoÓó\nPpQqRrSsTtUuÚúÜüVvWw\nXxYyZz\n0123456789" },
    { @"pl", "Aa", "AaĄąBbCcĆćDdEeĘęFfGg\nHhIiJjKkLlŁłMmNnŃńOo\nÓóPpRrSsŚśTtUuWwYyZz\nŹźŻż\n0123456789" },
    { @"ro", "Aa", "AaĂăÂâBbCcDdEeFfGgHh\nIiÎîJjKkLlMmNnOoPpQq\nRrSsȘșTtȚțUuVvWwXxYy\nZz\n0123456789" },
    { @"tr", "Aa", "AaBbCcÇçDdEeFfGgĞğHh\nIıİiİJjKkLlMmNnOoÖö\nPpRrSsŞşTtUuÜüVvYyZz\n0123456789" },
    { @"vi", "Aa", "AaÀàẢảÃãÁáẠạĂăẰằẲẳẴẵ\nẮắẶặÂâẦầẨẩẪẫẤấẬậBbCc\nDdĐđEeÈèẺẻẼẽÉéẸẹÊêỀề\nỂểỄễẾếỆệGgHhIiÌìỈỉĨĩ\nÍíỊịKkLlMmNnOoÒòỎỏÕõ\nÓóỌọÔôỒồỔổỖỗỐốỘộƠơỜờ\nỞởỠỡỚớỢợPpQqRrSsTtUu\nÙùỦủŨũÚúỤụƯưỪừỬửỮữỨứ\nỰựVvXxYyỲỳỶỷỸỹÝýỴỵ\n0123456789" },
    { @"el", "Αα", "ΑαΆάΒβΓγΔδΕεΈέΖζΗηΉή\nΘθΙιΊίΪϊΐΚκΛλΜμΝνΞξ\nΟοΌόΠπΡρΣσΣςΤτΥυΎύΫϋ\nΰΦφΧχΨψΩωΏώ\n0123456789" },
    { @"ru", "Аа", "АаБбВвГгДдЕеЁёЖжЗзИи\nЙйКкЛлМмНнОоПпРрСсТт\nУуФфХхЦцЧчШшЩщЪъЫыЬь\nЭэЮюЯя\n0123456789" },
    { @"sr", "Аа", "АаБбВвГгДдЂђЕеЖжЗзИи\nЈјКкЛлЉљМмНнЊњОоПпРр\nСсТтЋћУуФфХхЦцЧчЏџШш\n0123456789" },
    { @"uk", "Аа", "АаБбВвГгҐґДдЕеЄєЖжЗз\nИиІіЇїЙйКкЛлМмНнОоПп\nРрСсТтУуФфХхЦцЧчШшЩщ\nЬьЮюЯя\n0123456789" },
};

// Scripts of which most fonts have none, in the order in which the language a font is made for is looked for: Korean,
// Chinese and Japanese fonts have characters of the others too, but not all of those before them.
static const struct SampleText scriptSamples[] = {
    { @"ko", "가", "가거고구그기나너노누느니\n다더도두드디라러로루르리\n마머모무므미바버보부브비\n사서소수스시아어오우으이\n자저조주즈지차처초추츠치\n카커코쿠크키타터토투트티\n파퍼포푸프피하허호후흐히\n0123456789" },
    { @"zh-Hans", "爱", "爱帮笔辩补曹阐趁虫词翠胆\n岛顶断额范奋伏盖给关规号\n护唤会鸡记价简讲羯晋剧开\n裤腊篮垒坜恋淋浏录络麦闷\n灭娜涅盘飘谱迁抢寝驱绕萨\n烧圣势书双塑贪讨听弯伟问\n牺峡现销刑学鸭扬业忆饮哟\n娱园孕责长针织锺筑兹佐\n0123456789" },
    { @"ja", "あ", "ぁあぃいぅうぇえぉおかが\nきぎくぐけげこごさざしじ\nすずせぜそぞただちぢっつ\nづてでとどなにぬねのはば\nぱひびぴふぶぷへべぺほぼ\nぽまみむめもゃやゅゆょよ\nらりるれろゎわゐゑをん亜\n挨悪圧扱闇囲尉畏胃萎壱稲\n0123456789" },
    { @"zh-Hant", "卜", "卜佈壯見妳爭則拏計個島書\n納訓閃務婁從敘現組訪連麥\n喬悶殼稅華買開順僅媽業煙\n經裡資達飾壽慘漸禍網蓋趙\n銘麼噴廢撐樞碼練誕諸賭銳\n駛學擇橫積褲輸錫龍應濫禪\n膽賽闊壘禮藍鎮騎獸藝邊麗\n繼釋屬譽權邏廳\n0123456789" },
    { @"ar", "ا", "ءأؤإئاآبةتثج\nحخدذرزسشصضطظ\nعغفقكلمنهوىي\n0123456789" },
    { @"fa", "آ", "آاءأؤئبپتثجچ\nحخدذرزژسشصضط\nظعغفقکگلمنوه\nةی\n۰۱۲۳۴۵۶۷۸۹" },
    { @"ur", "ا", "ابپتٹثجچحخدڈ\nذرڑزژسشصضطظع\nغفقکگلمنوہھء\nیے\n0123456789" },
    { @"he", "א", "אבגדהוזחטיכך\nלמםנןסעפףצץק\nרשת\n0123456789" },
    { @"yi", "א", "אבגדהוזחטיכך\nלמםנןסעףצץקר\nשת\n0123456789" },
    { @"th", "ก", "ฯกขฃคฅฆงจฉชซ\nฌญฎฏฐฑฒณดตถท\nธนบปผฝพฟภมยร\nฤลฦวศษสหฬอฮะ\nาๅำเแโใไ\n0123456789" },
    { @"lo", "ກ", "ກຂຄງຈສຊຍດຕຖທ\nນບປຜຝພຟມຢຣລວ\nຫໜໝອຮຯະາຳຽເແ\nໂໃໄ\n0123456789" },
    { @"hi", "अ", "ॐअआइईउऊऋऌऍएऐ\nऑओऔकखगघङचछजझ\nञटठडढणतथदधनप\nफबभमयरलळवशषस\nहऽ\n0123456789" },
    { @"bn", "অ", "অআইঈউঊঋৠঌৡএঐ\nওঔকখগঘঙচছজঝঞ\nটঠডঢণতৎথদধনপ\nফবভমযরলশষসহঽ\n০১২৩৪৫৬৭৮৯" },
    { @"gu", "અ", "ૐઅઆઇઈઉઊઋૠઍએઐ\nઑઓઔકખગઘઙચછજઝ\nઞટઠડઢણતથદધનપ\nફબભમયરલવશષસહ\nળઽ\n0123456789" },
    { @"pa", "ੳ", "ੴੳਉਊਓਅਆਐਔੲਇਈ\nਏਸਹਕਖਗਘਙਚਛਜਝ\nਞਟਠਡਢਣਤਥਦਧਨਪ\nਫਬਭਮਯਰਲਵੜ\n0123456789" },
    { @"ta", "அ", "அஆஇஈஉஊஎஏஐஒஓஔ\nஃகஙசஞடணதநபமய\nரலவழளறனஜஷஸஹ\n0123456789" },
    { @"te", "అ", "అఆఇఈఉఊఋౠఌౡఎఏ\nఐఒఓఔకఖగఘఙచఛజ\nఝఞటఠడఢణతథదధన\nపఫబభమయరఱలవశష\nసహళ\n0123456789" },
    { @"kn", "ಅ", "ಅಆಇಈಉಊಋೠಌೡಎಏ\nಐಒಓಔಕಖಗಘಙಚಛಜ\nಝಞಟಠಡಢಣತಥದಧನ\nಪಫಬಭಮಯರಱಲವಶಷ\nಸಹಳಽ\n0123456789" },
    { @"ml", "അ", "അആഇഈഉഊഋഎഏഐഒഓ\nഔകഖഗഘങചഛജഝഞട\nഠഡഢണതഥദധനപഫബ\nഭമയരലവശഷസഹളഴ\nറ\n0123456789" },
    { @"or", "ଅ", "ଅଆଇଈଉଊଋଏଐଓଔକ\nଖଗଘଙଚଛଜଝଞଟଠଡ\nଢଣତଥଦଧନପଫବଭମ\nଯୟରଲଳଵୱଶଷସହ\n0123456789" },
    { @"si", "අ", "අආඇඈඉඊඋඌඍඑඒඓ\nඔඕඖකඛගඝඞඟචඡජ\nඣඥඤටඨඩඪණඬතථද\nධනඳපඵබභමඹයරල\nවශෂසහළෆ\n0123456789" },
    { @"km", "ក", "កខគឃងចឆជឈញដឋ\nឌឍណតថទធនបផពភ\nមយរឫឬលឭឮវសហឡ\nអឥឦឧឩឪឯឰឱឲឳ\n0123456789" },
    { @"my", "က", "ကခဂဃငစဆဇဈဉညဋ\nဌဍဎဏတထဒဓနပဖဗ\nဘမယရလဝသဟဠအဣဤ\nဥဦဧဩဪဿ\n၀၁၂၃၄၅၆၇၈၉" },
    { @"bo", "ཀ", "ཀཁགངཅཆཇཉཏཊཐཋ\nདཌནཎཔཕབམཙཚཛཝ\nཞཟའཡརཪལཤཥསཧཨ\n0123456789" },
    { @"am", "ሀ", "ሀሃሆሊልሐሓሖሙሜሟሢ\nሥረራሮሱሴሷሺሽቀቃቆ\nቋበባቦቩቬቯቲትቸቻቾ\nኁኄኈኌኑኔኗኚኝአኣኦ\nኩኬኰኴኹኼወዋዎዒዕዙ\nዜዟዢዥየያዮዲድጀጃጆ\nጉጌጐጔጡጤጧጪጭጰጳጶ\nጹጼጿፂፅፉፌፏፒፕ\n0123456789" },
};

static const struct SampleText symbolSamples[] = {
    { @"", "🍇", "🍇🍈🍉🍊🍌🍍🍎🍏🍑🍒🍓\n🌷🌸🌹🌺🌻🌼" },
    { @"", "Ψ", "ΓΔΘΛΞΠΣΦΨΩ\nαβγδεζηθλμ\n+−×÷=≠≤≥" },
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
    text = [text substringToIndex: [text rangeOfString: @"\n" options: NSBackwardsSearch].location];
    return hasCharacters(font, [text stringByReplacingOccurrencesOfString: @"\n" withString: @""]);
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

// The texts are our own. How the arguments select one was observed on macOS 26 by calls of the two names: NULL stands
// for English; a language without a sample and a kind other than 0 to 2 give an empty string.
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
// Differences: the actual language can be another one on macOS, such as "zh" for Chinese. A font for all of Chinese,
// Japanese and Korean gives Korean here. A symbol font without a sample here gives its first characters.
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
