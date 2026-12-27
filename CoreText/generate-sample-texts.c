// Writes the tables of CTFontSampleString.m from the alphabets of the Unicode CLDR (the exemplar characters in ICU):
//   cc generate-sample-texts.c -licui18n -licuuc -o generate && ./generate
// A sample has the letters of the language in its sorting order, capital and small letter side by side, and its digits.
// The short one is the first letter of an index in that language, or of the sample if that has none.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unicode/uchar.h>
#include <unicode/ucol.h>
#include <unicode/ulocdata.h>
#include <unicode/unumsys.h>
#include <unicode/uscript.h>
#include <unicode/ustring.h>

enum { kMostLetters = 100, kPairsPerLine = 10, kLettersPerLine = 12 };

static UCollator *collator;

static int compare(const void *a, const void *b)
{
    UChar first[2], second[2];
    int32_t i = 0, k = 0;
    U16_APPEND_UNSAFE(first, i, *(const UChar32 *) a);
    U16_APPEND_UNSAFE(second, k, *(const UChar32 *) b);
    UCollationResult result = ucol_strcoll(collator, first, i, second, k);
    return result == UCOL_LESS ? -1 : result == UCOL_GREATER ? 1 : *(const UChar32 *) a - *(const UChar32 *) b;
}

static USet *exemplars(const char *language, ULocaleDataExemplarSetType type, UErrorCode *error)
{
    ULocaleData *data = ulocdata_open(language, error);
    USet *set = ulocdata_getExemplarSet(data, NULL, 0, type, error);
    ulocdata_close(data);
    return set;
}

// A plain consonant and one of the vowels a, eo, o, u, eu and i: every Korean font has these.
static int isPlainSyllable(UChar32 c)
{
    int syllable = c - 0xac00, consonant = syllable / 588, vowel = syllable % 588 / 28;
    return syllable >= 0 && syllable < 11172 && syllable % 28 == 0 && strchr("\1\4\10\12\15", consonant ?: 0xff) == NULL &&
           (vowel == 0 || vowel == 4 || vowel == 8 || vowel == 13 || vowel == 18 || vowel == 20);
}

static void print(UChar32 c)
{
    char text[5] = "";
    int32_t length = 0;
    U8_APPEND_UNSAFE(text, length, c);
    printf("%s", text);
}

static UChar32 capital(UChar32 c, const char *language)
{
    if (c == 'i' && strcmp(language, "tr") == 0)
        return 0x130;
    return u_toupper(c);
}

static void sample(const char *language)
{
    UErrorCode error = U_ZERO_ERROR;
    USet *index = exemplars(language, ULOCDATA_ES_INDEX, &error);
    USet *set = exemplars(language, ULOCDATA_ES_STANDARD, &error);
    // Letters only names and loanwords have, which (or whose capitals) fonts for Chinese, Japanese and Korean lack.
    if (strcmp(language, "fr") == 0)
        uset_remove(set, 0xff);
    if (strcmp(language, "fi") == 0) {
        uset_remove(set, 0x161);
        uset_remove(set, 0x17e);
    }
    // Chinese: the characters only one of the two ways of writing has.
    if (strncmp(language, "zh", 2) == 0)
        uset_removeAll(set, exemplars(strcmp(language, "zh-Hans") == 0 ? "zh-Hant" : "zh-Hans", ULOCDATA_ES_STANDARD, &error));
    // Japanese: hiragana, then characters the alphabets of Chinese here do not have.
    if (strcmp(language, "ja") == 0) {
        uset_removeAll(set, exemplars("zh-Hans", ULOCDATA_ES_STANDARD, &error));
        uset_removeAll(set, exemplars("zh-Hant", ULOCDATA_ES_STANDARD, &error));
    }
    static UChar32 letters[30000];
    int count = 0;
    for (int32_t i = 0; i < uset_getItemCount(set); i++) {
        UChar32 start, end;
        UErrorCode itemError = U_ZERO_ERROR;
        if (uset_getItem(set, i, &start, &end, NULL, 0, &itemError) != 0)
            continue; // letters of several characters
        for (UChar32 c = start; c <= end; c++) {
            if ((U_GET_GC_MASK(c) & (U_GC_LU_MASK | U_GC_LL_MASK | U_GC_LO_MASK)) &&
                !(strcmp(language, "ja") == 0 && uscript_getScript(c, &itemError) == USCRIPT_KATAKANA) &&
                !(strcmp(language, "ko") == 0 && !isPlainSyllable(c)))
                letters[count++] = c;
        }
    }
    collator = ucol_open(language, &error);
    if (U_FAILURE(error) || count == 0) {
        fprintf(stderr, "%s: %s\n", language, u_errorName(error));
        exit(1);
    }
    ucol_setStrength(collator, UCOL_TERTIARY);
    qsort(letters, count, sizeof(*letters), compare);
    if (strcmp(language, "ja") == 0)
        count = 8 * kLettersPerLine;
    int step = (count + kMostLetters - 1) / kMostLetters;
    UChar32 first = letters[0];
    for (int i = count - 1; i >= 0; i--) {
        if (uset_contains(index, letters[i]) || uset_contains(index, capital(letters[i], language)))
            first = letters[i];
    }
    int pairs = capital(first, language) != first;
    printf("    { @\"%s\", \"", language);
    if (pairs)
        print(capital(first, language));
    print(first);
    printf("\", \"");
    for (int i = 0, printed = 0; i < count; i += step, printed++) {
        if (printed > 0 && printed % (pairs ? kPairsPerLine : kLettersPerLine) == 0)
            printf("\\n");
        if (pairs && capital(letters[i], language) != letters[i])
            print(capital(letters[i], language));
        print(letters[i]);
    }
    UChar digits[32] = u"0123456789";
    UNumberingSystem *system = unumsys_open(language, &error);
    if (!unumsys_isAlgorithmic(system) && unumsys_getRadix(system) == 10)
        unumsys_getDescription(system, digits, 32, &error);
    char text[64];
    u_strToUTF8(text, sizeof(text), NULL, digits, -1, &error);
    printf("\\n%s\" },\n", text);
}

int main(void)
{
    const char *general[] = { "en", "ca", "fr", "id", "it", "ms", "nl", "pt", "da", "nb", "nn", "no", "fi", "sv", "cs", "hu", "sk", "de", "es", "pl",
                              "ro", "tr", "vi", "el", "ru", "sr", "uk" };
    const char *scripts[] = { "ko", "zh-Hans", "ja", "zh-Hant", "ar", "fa", "ur", "he", "yi", "th", "lo", "hi", "bn", "gu", "pa", "ta", "te", "kn",
                              "ml", "or", "si", "km", "my", "bo", "am" };
    printf("static const struct SampleText samples[] = {\n");
    for (size_t i = 0; i < sizeof(general) / sizeof(*general); i++)
        sample(general[i]);
    printf("};\n\nstatic const struct SampleText scriptSamples[] = {\n");
    for (size_t i = 0; i < sizeof(scripts) / sizeof(*scripts); i++)
        sample(scripts[i]);
    printf("};\n");
    return 0;
}
