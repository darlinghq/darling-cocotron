#include <stddef.h>

// A strict reading of what O2PDFUpdate appends to a file, sharing nothing with the tolerant parser. The output has to
// begin with the base, and the appended part has to be spelled exactly as the writer spells it (ISO 32000-1 7.5.4 to
// 7.5.8), with an object for each of the numbers, which are given in ascending order. NULL if so, else what is wrong.
const char *O2PDFUpdateCheckBytes(const unsigned char *output, size_t outputLength, const unsigned char *base,
                                  size_t baseLength, const long *numbers, size_t count);
