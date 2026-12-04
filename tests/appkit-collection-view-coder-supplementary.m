// CFLAGS: -framework Foundation -framework AppKit
//
// Regression test for NSCollectionView keyed unarchiving (initWithCoder:) and
// supplementary view registration, creation, rendering, reuse/recycling on
// scroll, layout switch, reloadData, and cleanup on dealloc.

#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

@interface CoderStandInLayout : NSCollectionViewLayout @end
@implementation CoderStandInLayout @end

// What macOS archives for a collection view's layout: a private core object holding it under UICollectionLayout
@interface CoreStandIn : NSObject <NSCoding> {
@public
    id layout;
}
@end
@implementation CoreStandIn
- (void) dealloc {
    [layout release];
    [super dealloc];
}
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: layout forKey: @"UICollectionLayout"];
}
- (instancetype) initWithCoder: (NSCoder *) coder { return [super init]; }
@end

// The keys macOS writes for an NSCollectionView (observed by archiving a collection view with the public API on
// macOS 26.7.3 and 10.14.4)
@interface CollectionViewStandIn : NSObject <NSCoding> {
@public
    id layout;
    id coreObject;
    id backgroundColors;
    BOOL hasSelectable, selectable, hasMultiple, allowsMultiple, hasAvoids, avoidsEmpty;
    NSSize minItemSize, maxItemSize;
    NSInteger maxRows, maxCols;
    id itemPrototype;
}
@end

@implementation CollectionViewStandIn
- (void) dealloc {
    [layout release];
    [coreObject release];
    [backgroundColors release];
    [itemPrototype release];
    [super dealloc];
}
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeRect: NSMakeRect(0, 0, 200, 100) forKey: @"NSFrame"];
    if (coreObject != nil)
        [coder encodeObject: coreObject forKey: @"NSCollectionViewCore"];
    if (backgroundColors != nil)
        [coder encodeObject: backgroundColors forKey: @"NSBackgroundColors"];
    if (hasSelectable)
        [coder encodeBool: selectable forKey: @"NSSelectable"];
    if (hasMultiple)
        [coder encodeBool: allowsMultiple forKey: @"NSAllowsMultipleSelection"];
    if (hasAvoids)
        [coder encodeBool: avoidsEmpty forKey: @"NSAvoidsEmptySelection"];
    if (!NSEqualSizes(minItemSize, NSZeroSize))
        [coder encodeSize: minItemSize forKey: @"NSMinGridSize"];
    if (!NSEqualSizes(maxItemSize, NSZeroSize))
        [coder encodeSize: maxItemSize forKey: @"NSMaxGridSize"];
    if (maxRows != 0)
        [coder encodeInteger: maxRows forKey: @"NSMaxNumberOfGridRows"];
    if (maxCols != 0)
        [coder encodeInteger: maxCols forKey: @"NSMaxNumberOfGridColumns"];
    if (itemPrototype != nil)
        [coder encodeObject: itemPrototype forKey: @"NSItemPrototype"];
}
- (instancetype) initWithCoder: (NSCoder *) coder { return [super init]; }
@end

static NSCollectionView *unarchiveStandIn(CollectionViewStandIn *standIn)
{
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    [archiver setClassName: @"NSCollectionView" forClass: [CollectionViewStandIn class]];
    [archiver setClassName: @"_NSCollectionViewCore" forClass: [CoreStandIn class]];
    [archiver encodeObject: standIn forKey: @"root"];
    [archiver finishEncoding];
    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
    return [unarchiver decodeObjectForKey: @"root"];
}

static CoreStandIn *coreWithLayout(id layout)
{
    CoreStandIn *core = [[[CoreStandIn alloc] init] autorelease];
    core->layout = [layout retain];
    return core;
}

static void test_keyed_unarchiving(void)
{
    CoderStandInLayout *customLayout = [[[CoderStandInLayout alloc] init] autorelease];
    NSCollectionViewItem *proto = [[[NSCollectionViewItem alloc] init] autorelease];
    NSArray *colors = [NSArray arrayWithObject: [NSColor redColor]];

    CollectionViewStandIn *s1 = [[[CollectionViewStandIn alloc] init] autorelease];
    s1->coreObject = [coreWithLayout(customLayout) retain];
    s1->backgroundColors = [colors retain];
    s1->hasSelectable = YES; s1->selectable = YES;
    s1->hasMultiple = YES; s1->allowsMultiple = YES;
    s1->hasAvoids = YES; s1->avoidsEmpty = YES;
    s1->minItemSize = NSMakeSize(20, 30); s1->maxItemSize = NSMakeSize(80, 90);
    s1->maxRows = 4; s1->maxCols = 5; s1->itemPrototype = [proto retain];
    NSCollectionView *cv1 = unarchiveStandIn(s1);
    expect([cv1 isKindOfClass: [NSCollectionView class]], "unarchived NSCollectionView instance");
    expect([cv1.collectionViewLayout isKindOfClass: [CoderStandInLayout class]] && [cv1.collectionViewLayout collectionView] == cv1,
           "initWithCoder: decodes the layout from NSCollectionViewCore and attaches collectionView");
    expect([[cv1 backgroundColors] isEqual: colors], "initWithCoder: decodes NSBackgroundColors");
    expect([cv1 isSelectable] == YES && [cv1 allowsMultipleSelection] == YES && [cv1 allowsEmptySelection] == NO,
           "initWithCoder: decodes selection flags (NSAvoidsEmptySelection means no empty selection)");
    expect(NSEqualSizes([cv1 minItemSize], NSMakeSize(20, 30)) && NSEqualSizes([cv1 maxItemSize], NSMakeSize(80, 90)),
           "initWithCoder: decodes NSMinGridSize and NSMaxGridSize");
    expect([cv1 maxNumberOfRows] == 4 && [cv1 maxNumberOfColumns] == 5 && [cv1 itemPrototype] != nil,
           "initWithCoder: decodes the grid limits and NSItemPrototype");

    CollectionViewStandIn *s2 = [[[CollectionViewStandIn alloc] init] autorelease];
    NSCollectionView *cv2 = unarchiveStandIn(s2);
    expect([cv2.collectionViewLayout isKindOfClass: [NSCollectionViewFlowLayout class]] &&
           [cv2 allowsEmptySelection] == YES && [cv2 isSelectable] == NO,
           "initWithCoder: without the keys the layout is a flow layout, empty selection is allowed, not selectable");

    CollectionViewStandIn *sBad = [[[CollectionViewStandIn alloc] init] autorelease];
    sBad->coreObject = [coreWithLayout(@"not-a-layout") retain];
    sBad->backgroundColors = [@"not-an-array" retain]; sBad->itemPrototype = [@"not-an-item" retain];
    sBad->maxRows = -3; sBad->maxCols = -7;
    NSCollectionView *cvBad = unarchiveStandIn(sBad);
    expect([cvBad.collectionViewLayout isKindOfClass: [NSCollectionViewFlowLayout class]] &&
           [cvBad maxNumberOfRows] == 0 && [cvBad maxNumberOfColumns] == 0 &&
           [cvBad itemPrototype] == nil && [[cvBad backgroundColors] count] == 1,
           "initWithCoder: clamps negative counts and ignores wrong-type layout/colors/prototype");
}

// A keyed archive of a collection view made on macOS 26.7.3 with the public API: a flow layout with an item size
// of 11 x 12, selectable, multiple selection, no empty selection, 3 rows, 4 columns, grid sizes {5, 6} and {50, 60}
// and two background colors
static NSString *const macOSArchive =
    @"YnBsaXN0MDDUAQIDBAUGBwpYJHZlcnNpb25ZJGFyY2hpdmVyVCR0b3BYJG9iamVjdHMSAAGGoF8QD05TS2V5ZWRBcmNoaXZlctEI"
    @"CVRyb290gAGvEBULDC8wNjpAQUdMUFFSWGRqa29yeHtVJG51bGzfEBENDg8QERITFBUWFxgZGhscHR4fICEhISQlJicoKSorIS0o"
    @"XxAVTlNNYXhOdW1iZXJPZkdyaWRSb3dzXxAYTlNNYXhOdW1iZXJPZkdyaWRDb2x1bW5zXxAfTlNEcmFnZ2luZ1NvdXJjZU1hc2tG"
    @"b3JOb25Mb2NhbF8QJk5TVmlld1dhbnRzQmVzdFJlc29sdXRpb25PcGVuR0xTdXJmYWNlXxAZTlNBbGxvd3NNdWx0aXBsZVNlbGVj"
    @"dGlvblxOU1NlbGVjdGFibGVfEBxOU0RyYWdnaW5nU291cmNlTWFza0ZvckxvY2FsViRjbGFzc1hOU3ZGbGFnc18QEk5TQmFja2dy"
    @"b3VuZENvbG9yc18QD05TTmV4dFJlc3BvbmRlcl8QFE5TQ29sbGVjdGlvblZpZXdDb3JlW05TRnJhbWVTaXplXU5TTWluR3JpZFNp"
    @"emVfEBZOU0F2b2lkc0VtcHR5U2VsZWN0aW9uXU5TTWF4R3JpZFNpemVdTlNOaWJUb3VjaEJhchADEAQQAAkJCRP//////////4AU"
    @"EQEAgAyAAIADgAKACgmAC4AAWnsyMDAsIDEwMH3TFDEyMzQhXxASVUlDb2xsZWN0aW9uTGF5b3V0XxAZVUlBbGxvd3NNdWx0aXBs"
    @"ZVNlbGVjdGlvboAJgAQJ0jcUODlaTlNJdGVtU2l6ZYAFgAjTOxQ8PT4/Wk5TLnNpemV2YWxaTlMuc3BlY2lhbIAGgAcQAlh7MTEs"
    @"IDEyfdJCQ0RFWiRjbGFzc25hbWVYJGNsYXNzZXNXTlNWYWx1ZaJERlhOU09iamVjdNJCQ0hJXxAaTlNDb2xsZWN0aW9uVmlld0Zs"
    @"b3dMYXlvdXSjSktGXxAaTlNDb2xsZWN0aW9uVmlld0Zsb3dMYXlvdXRfEBZOU0NvbGxlY3Rpb25WaWV3TGF5b3V00kJDTU5fEBVf"
    @"TlNDb2xsZWN0aW9uVmlld0NvcmWiT0ZfEBVfTlNDb2xsZWN0aW9uVmlld0NvcmVWezUsIDZ9WHs1MCwgNjB90lMUVFdaTlMub2Jq"
    @"ZWN0c6JVVoANgBKAE9YUWVpbXF1eX2BhYmNcTlNDb21wb25lbnRzVU5TUkdCXE5TQ29sb3JTcGFjZV8QEk5TQ3VzdG9tQ29sb3JT"
    @"cGFjZV8QEE5TTGluZWFyRXhwb3N1cmWAEUcxIDAgMCAxTxAdMC45ODU5NTQxNjU1IDAgMC4wMjY5NDAwNTE0NwAQAYAOQTHTZWYU"
    @"Z2hpVE5TSURVTlNJQ0MQB4APgBBPEQxIAAAMSExpbm8CEAAAbW50clJHQiBYWVogB84AAgAJAAYAMQAAYWNzcE1TRlQAAAAASUVD"
    @"IHNSR0IAAAAAAAAAAAAAAAAAAPbWAAEAAAAA0y1IUCAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
    @"AAAAAAARY3BydAAAAVAAAAAzZGVzYwAAAYQAAABsd3RwdAAAAfAAAAAUYmtwdAAAAgQAAAAUclhZWgAAAhgAAAAUZ1hZWgAAAiwA"
    @"AAAUYlhZWgAAAkAAAAAUZG1uZAAAAlQAAABwZG1kZAAAAsQAAACIdnVlZAAAA0wAAACGdmlldwAAA9QAAAAkbHVtaQAAA/gAAAAU"
    @"bWVhcwAABAwAAAAkdGVjaAAABDAAAAAMclRSQwAABDwAAAgMZ1RSQwAABDwAAAgMYlRSQwAABDwAAAgMdGV4dAAAAABDb3B5cmln"
    @"aHQgKGMpIDE5OTggSGV3bGV0dC1QYWNrYXJkIENvbXBhbnkAAGRlc2MAAAAAAAAAEnNSR0IgSUVDNjE5NjYtMi4xAAAAAAAAAAAA"
    @"AAASc1JHQiBJRUM2MTk2Ni0yLjEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFhZWiAA"
    @"AAAAAADzUQABAAAAARbMWFlaIAAAAAAAAAAAAAAAAAAAAABYWVogAAAAAAAAb6IAADj1AAADkFhZWiAAAAAAAABimQAAt4UAABja"
    @"WFlaIAAAAAAAACSgAAAPhAAAts9kZXNjAAAAAAAAABZJRUMgaHR0cDovL3d3dy5pZWMuY2gAAAAAAAAAAAAAABZJRUMgaHR0cDov"
    @"L3d3dy5pZWMuY2gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAZGVzYwAAAAAAAAAuSUVDIDYx"
    @"OTY2LTIuMSBEZWZhdWx0IFJHQiBjb2xvdXIgc3BhY2UgLSBzUkdCAAAAAAAAAAAAAAAuSUVDIDYxOTY2LTIuMSBEZWZhdWx0IFJH"
    @"QiBjb2xvdXIgc3BhY2UgLSBzUkdCAAAAAAAAAAAAAAAAAAAAAAAAAAAAAGRlc2MAAAAAAAAALFJlZmVyZW5jZSBWaWV3aW5nIENv"
    @"bmRpdGlvbiBpbiBJRUM2MTk2Ni0yLjEAAAAAAAAAAAAAACxSZWZlcmVuY2UgVmlld2luZyBDb25kaXRpb24gaW4gSUVDNjE5NjYt"
    @"Mi4xAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB2aWV3AAAAAAATpP4AFF8uABDPFAAD7cwABBMLAANcngAAAAFYWVogAAAAAABM"
    @"CVYAUAAAAFcf521lYXMAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAKPAAAAAnNpZyAAAAAAQ1JUIGN1cnYAAAAAAAAEAAAAAAUA"
    @"CgAPABQAGQAeACMAKAAtADIANwA7AEAARQBKAE8AVABZAF4AYwBoAG0AcgB3AHwAgQCGAIsAkACVAJoAnwCkAKkArgCyALcAvADB"
    @"AMYAywDQANUA2wDgAOUA6wDwAPYA+wEBAQcBDQETARkBHwElASsBMgE4AT4BRQFMAVIBWQFgAWcBbgF1AXwBgwGLAZIBmgGhAakB"
    @"sQG5AcEByQHRAdkB4QHpAfIB+gIDAgwCFAIdAiYCLwI4AkECSwJUAl0CZwJxAnoChAKOApgCogKsArYCwQLLAtUC4ALrAvUDAAML"
    @"AxYDIQMtAzgDQwNPA1oDZgNyA34DigOWA6IDrgO6A8cD0wPgA+wD+QQGBBMEIAQtBDsESARVBGMEcQR+BIwEmgSoBLYExATTBOEE"
    @"8AT+BQ0FHAUrBToFSQVYBWcFdwWGBZYFpgW1BcUF1QXlBfYGBgYWBicGNwZIBlkGagZ7BowGnQavBsAG0QbjBvUHBwcZBysHPQdP"
    @"B2EHdAeGB5kHrAe/B9IH5Qf4CAsIHwgyCEYIWghuCIIIlgiqCL4I0gjnCPsJEAklCToJTwlkCXkJjwmkCboJzwnlCfsKEQonCj0K"
    @"VApqCoEKmAquCsUK3ArzCwsLIgs5C1ELaQuAC5gLsAvIC+EL+QwSDCoMQwxcDHUMjgynDMAM2QzzDQ0NJg1ADVoNdA2ODakNww3e"
    @"DfgOEw4uDkkOZA5/DpsOtg7SDu4PCQ8lD0EPXg96D5YPsw/PD+wQCRAmEEMQYRB+EJsQuRDXEPURExExEU8RbRGMEaoRyRHoEgcS"
    @"JhJFEmQShBKjEsMS4xMDEyMTQxNjE4MTpBPFE+UUBhQnFEkUahSLFK0UzhTwFRIVNBVWFXgVmxW9FeAWAxYmFkkWbBaPFrIW1hb6"
    @"Fx0XQRdlF4kXrhfSF/cYGxhAGGUYihivGNUY+hkgGUUZaxmRGbcZ3RoEGioaURp3Gp4axRrsGxQbOxtjG4obshvaHAIcKhxSHHsc"
    @"oxzMHPUdHh1HHXAdmR3DHeweFh5AHmoelB6+HukfEx8+H2kflB+/H+ogFSBBIGwgmCDEIPAhHCFIIXUhoSHOIfsiJyJVIoIiryLd"
    @"IwojOCNmI5QjwiPwJB8kTSR8JKsk2iUJJTglaCWXJccl9yYnJlcmhya3JugnGCdJJ3onqyfcKA0oPyhxKKIo1CkGKTgpaymdKdAq"
    @"Aio1KmgqmyrPKwIrNitpK50r0SwFLDksbiyiLNctDC1BLXYtqy3hLhYuTC6CLrcu7i8kL1ovkS/HL/4wNTBsMKQw2zESMUoxgjG6"
    @"MfIyKjJjMpsy1DMNM0YzfzO4M/E0KzRlNJ402DUTNU01hzXCNf02NzZyNq426TckN2A3nDfXOBQ4UDiMOMg5BTlCOX85vDn5OjY6"
    @"dDqyOu87LTtrO6o76DwnPGU8pDzjPSI9YT2hPeA+ID5gPqA+4D8hP2E/oj/iQCNAZECmQOdBKUFqQaxB7kIwQnJCtUL3QzpDfUPA"
    @"RANER0SKRM5FEkVVRZpF3kYiRmdGq0bwRzVHe0fASAVIS0iRSNdJHUljSalJ8Eo3Sn1KxEsMS1NLmkviTCpMcky6TQJNSk2TTdxO"
    @"JU5uTrdPAE9JT5NP3VAnUHFQu1EGUVBRm1HmUjFSfFLHUxNTX1OqU/ZUQlSPVNtVKFV1VcJWD1ZcVqlW91dEV5JX4FgvWH1Yy1ka"
    @"WWlZuFoHWlZaplr1W0VblVvlXDVchlzWXSddeF3JXhpebF69Xw9fYV+zYAVgV2CqYPxhT2GiYfViSWKcYvBjQ2OXY+tkQGSUZOll"
    @"PWWSZedmPWaSZuhnPWeTZ+loP2iWaOxpQ2maafFqSGqfavdrT2una/9sV2yvbQhtYG25bhJua27Ebx5veG/RcCtwhnDgcTpxlXHw"
    @"cktypnMBc11zuHQUdHB0zHUodYV14XY+dpt2+HdWd7N4EXhueMx5KnmJeed6RnqlewR7Y3vCfCF8gXzhfUF9oX4BfmJ+wn8jf4R/"
    @"5YBHgKiBCoFrgc2CMIKSgvSDV4O6hB2EgITjhUeFq4YOhnKG14c7h5+IBIhpiM6JM4mZif6KZIrKizCLlov8jGOMyo0xjZiN/45m"
    @"js6PNo+ekAaQbpDWkT+RqJIRknqS45NNk7aUIJSKlPSVX5XJljSWn5cKl3WX4JhMmLiZJJmQmfyaaJrVm0Kbr5wcnImc951kndKe"
    @"QJ6unx2fi5/6oGmg2KFHobaiJqKWowajdqPmpFakx6U4pammGqaLpv2nbqfgqFKoxKk3qamqHKqPqwKrdavprFys0K1ErbiuLa6h"
    @"rxavi7AAsHWw6rFgsdayS7LCszizrrQltJy1E7WKtgG2ebbwt2i34LhZuNG5SrnCuju6tbsuu6e8IbybvRW9j74KvoS+/796v/XA"
    @"cMDswWfB48JfwtvDWMPUxFHEzsVLxcjGRsbDx0HHv8g9yLzJOsm5yjjKt8s2y7bMNcy1zTXNtc42zrbPN8+40DnQutE80b7SP9LB"
    @"00TTxtRJ1MvVTtXR1lXW2Ndc1+DYZNjo2WzZ8dp22vvbgNwF3IrdEN2W3hzeot8p36/gNuC94UThzOJT4tvjY+Pr5HPk/OWE5g3m"
    @"lucf56noMui86Ubp0Opb6uXrcOv77IbtEe2c7ijutO9A78zwWPDl8XLx//KM8xnzp/Q09ML1UPXe9m32+/eK+Bn4qPk4+cf6V/rn"
    @"+3f8B/yY/Sn9uv5L/tz/bf//0kJDbG1cTlNDb2xvclNwYWNlom5GXE5TQ29sb3JTcGFjZdJCQ3BxV05TQ29sb3KicEbWFFlaW1xd"
    @"XnR1YWJ3gBFHMCAwIDEgMU8QETAgMCAwLjk5ODE5OTIyNDUAgA5BMdJCQ3l6V05TQXJyYXmieUbSQkN8fV8QEE5TQ29sbGVjdGlv"
    @"blZpZXekfn+ARl8QEE5TQ29sbGVjdGlvblZpZXdWTlNWaWV3W05TUmVzcG9uZGVyAAgAEQAaACQAKQAyADcASQBMAFEAUwBrAHEA"
    @"lgCuAMkA6wEUATABPQFcAWMBbAGBAZMBqgG2AcQB3QHrAfkB+wH9Af8CAAIBAgICCwINAhACEgIUAhYCGAIaAhsCHQIfAioCMQJG"
    @"AmICZAJmAmcCbAJ3AnkCewKCAo0CmAKaApwCngKnAqwCtwLAAsgCywLUAtkC9gL6AxcDMAM1A00DUANoA28DeAN9A4gDiwONA48D"
    @"kQOeA6sDsQO+A9MD5gPoA/AEEAQSBBQEFgQdBCIEKAQqBCwELhB6EH8QjBCPEJwQoRCpEKwQuRC7EMMQ1xDZENsQ4BDoEOsQ8BED"
    @"EQgRGxEiAAAAAAAAAgEAAAAAAAAAgQAAAAAAAAAAAAAAAAAAES4=";

static void test_archive_made_on_macos(void)
{
    NSData *data = [[[NSData alloc] initWithBase64EncodedString: macOSArchive options: 0] autorelease];
    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
    NSCollectionView *view = [unarchiver decodeObjectForKey: NSKeyedArchiveRootObjectKey];

    expect([view isKindOfClass: [NSCollectionView class]], "the archive made on macOS decodes to a collection view");
    expect([view.collectionViewLayout isKindOfClass: [NSCollectionViewFlowLayout class]] &&
           [view.collectionViewLayout collectionView] == view,
           "the archive's flow layout is the layout of the decoded view");
    expect([view isSelectable] && [view allowsMultipleSelection] && ![view allowsEmptySelection],
           "the archive's selection flags are restored");
    expect([view maxNumberOfRows] == 3 && [view maxNumberOfColumns] == 4 &&
           NSEqualSizes([view minItemSize], NSMakeSize(5, 6)) && NSEqualSizes([view maxItemSize], NSMakeSize(50, 60)),
           "the archive's grid limits are restored (%lu x %lu, %s, %s)", (unsigned long) [view maxNumberOfRows],
           (unsigned long) [view maxNumberOfColumns], [NSStringFromSize([view minItemSize]) UTF8String],
           [NSStringFromSize([view maxItemSize]) UTF8String]);
    expect([[view backgroundColors] count] == 2, "the archive's background colors are restored (%lu)",
           (unsigned long) [[view backgroundColors] count]);
}

static NSUInteger suppViewsMade, suppViewsReused, suppViewsDeallocated;

@interface TestSuppView : NSView {
@public
    NSInteger sectionTag;
    NSUInteger appliedAttributesCount;
}
@end
@implementation TestSuppView
- (void) applyLayoutAttributes: (NSCollectionViewLayoutAttributes *) attrs {
    appliedAttributesCount++;
}
- (void) prepareForReuse {
    suppViewsReused++;
    sectionTag = -1;
    [super prepareForReuse];
}
- (void) dealloc {
    suppViewsDeallocated++;
    [super dealloc];
}
@end

@interface AltSuppView : NSView @end
@implementation AltSuppView @end

@interface MockSuppNib : NSNib @end
@implementation MockSuppNib
- (BOOL) instantiateWithOwner: (id) owner topLevelObjects: (NSArray **) objects {
    if (objects != NULL)
        *objects = [NSArray arrayWithObject: [[[AltSuppView alloc] initWithFrame: NSZeroRect] autorelease]];
    return YES;
}
@end

@interface TestItem : NSCollectionViewItem @end
@implementation TestItem
- (void) loadView { self.view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease]; }
@end

@interface SuppTestLayout : NSCollectionViewLayout {
@public
    BOOL includeSupplementary;
}
@end
@implementation SuppTestLayout
- (NSSize) collectionViewContentSize { return NSMakeSize(200, 420); }
- (NSCollectionViewLayoutAttributes *) layoutAttributesForItemAtIndexPath: (NSIndexPath *) path {
    NSCollectionViewLayoutAttributes *a = [NSCollectionViewLayoutAttributes layoutAttributesForItemWithIndexPath: path];
    a.frame = NSMakeRect(0, path.section == 0 ? 40 : 260, 200, 120);
    return a;
}
- (NSCollectionViewLayoutAttributes *) layoutAttributesForSupplementaryViewOfKind: (NSCollectionViewSupplementaryElementKind) kind
                                                                      atIndexPath: (NSIndexPath *) path
{
    if (!includeSupplementary)
        return nil;
    NSCollectionViewLayoutAttributes *a =
        [NSCollectionViewLayoutAttributes layoutAttributesForSupplementaryViewOfKind: kind withIndexPath: path];
    CGFloat base = path.section == 0 ? 0 : 220;
    if ([kind isEqualToString: NSCollectionElementKindSectionHeader]) {
        a.frame = NSMakeRect(0, base, 200, 30);
        a.zIndex = 5;
    } else {
        a.frame = NSMakeRect(0, base + 170, 200, 25);
        a.zIndex = 2;
    }
    return a;
}
- (NSArray *) layoutAttributesForElementsInRect: (NSRect) rect {
    NSMutableArray *result = [NSMutableArray array];
    NSInteger sections = [self.collectionView numberOfSections];
    for (NSInteger s = 0; s < sections; s++) {
        NSIndexPath *sPath = [NSIndexPath indexPathForItem: 0 inSection: s];
        NSCollectionViewLayoutAttributes *h =
            [self layoutAttributesForSupplementaryViewOfKind: NSCollectionElementKindSectionHeader atIndexPath: sPath];
        if (h != nil && NSIntersectsRect(h.frame, rect))
            [result addObject: h];
        if ([self.collectionView numberOfItemsInSection: s] > 0) {
            NSCollectionViewLayoutAttributes *item = [self layoutAttributesForItemAtIndexPath: sPath];
            if (NSIntersectsRect(item.frame, rect))
                [result addObject: item];
        }
        NSCollectionViewLayoutAttributes *f =
            [self layoutAttributesForSupplementaryViewOfKind: NSCollectionElementKindSectionFooter atIndexPath: sPath];
        if (f != nil && NSIntersectsRect(f.frame, rect))
            [result addObject: f];
    }
    return result;
}
@end

@interface SuppDataSource : NSObject <NSCollectionViewDataSource> {
@public
    NSInteger sections;
    NSUInteger suppCallbacks;
    NSMutableArray *createdHeaders, *createdFooters;
}
@end
@implementation SuppDataSource
- (instancetype) init {
    if ((self = [super init]) != nil) {
        sections = 2;
        createdHeaders = [[NSMutableArray alloc] init];
        createdFooters = [[NSMutableArray alloc] init];
    }
    return self;
}
- (void) dealloc {
    [createdHeaders release];
    [createdFooters release];
    [super dealloc];
}
- (NSInteger) numberOfSectionsInCollectionView: (NSCollectionView *) view { return sections; }
- (NSInteger) collectionView: (NSCollectionView *) view numberOfItemsInSection: (NSInteger) section { return 1; }
- (NSCollectionViewItem *) collectionView: (NSCollectionView *) view
      itemForRepresentedObjectAtIndexPath: (NSIndexPath *) path
{
    return [view makeItemWithIdentifier: @"item" forIndexPath: path];
}
- (NSView *) collectionView: (NSCollectionView *) view
    viewForSupplementaryElementOfKind: (NSCollectionViewSupplementaryElementKind) kind
                          atIndexPath: (NSIndexPath *) path
{
    suppCallbacks++;
    NSString *ident = [kind isEqualToString: NSCollectionElementKindSectionHeader] ? @"hdr" : @"ftr";
    TestSuppView *v = (TestSuppView *) [view makeSupplementaryViewOfKind: kind withIdentifier: ident forIndexPath: path];
    if (v != nil) {
        suppViewsMade++;
        if ([v isKindOfClass: [TestSuppView class]])
            v->sectionTag = path.section;
        if ([kind isEqualToString: NSCollectionElementKindSectionHeader])
            [createdHeaders addObject: v];
        else
            [createdFooters addObject: v];
    }
    return v;
}
@end

// QUIRK test: an unregistered supplementary view raises NSInternalInconsistencyException (see makeSupplementaryViewOfKind:)
static BOOL makeRaises(NSCollectionView *view, NSString *identifier, NSIndexPath *path)
{
    @try {
        [view makeSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: identifier forIndexPath: path];
    } @catch (NSException *e) {
        return [[e name] isEqualToString: NSInternalInconsistencyException];
    }
    return NO;
}

static void test_supplementary_views_and_recycling(void)
{
    NSIndexPath *p00 = [NSIndexPath indexPathForItem: 0 inSection: 0];
    @autoreleasepool {
        NSCollectionView *regCV = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        expect(makeRaises(regCV, @"missing", p00), "makeSupplementaryViewOfKind: raises for an unregistered identifier");
        [regCV registerClass: [TestSuppView class] forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"temp"];
        NSView *tempView = [regCV makeSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"temp" forIndexPath: p00];
        expect([tempView isKindOfClass: [TestSuppView class]] && [tempView.identifier isEqualToString: @"temp"],
               "makeSupplementaryViewOfKind: instantiates registered class and sets identifier");
        [regCV registerClass: Nil forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"temp"];
        expect(makeRaises(regCV, @"temp", p00), "registerClass:Nil removes supplementary class registration");

        MockSuppNib *nib = [[[MockSuppNib alloc] init] autorelease];
        [regCV registerNib: nib forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"nibhdr"];
        NSView *nibView = [regCV makeSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"nibhdr" forIndexPath: p00];
        expect([nibView isKindOfClass: [AltSuppView class]] && [nibView.identifier isEqualToString: @"nibhdr"],
               "registerNib: instantiates view from registered nib");
        [regCV registerClass: Nil forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"nibhdr"];
        expect([regCV makeSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"nibhdr" forIndexPath: p00] != nil,
               "registerClass:Nil preserves existing nib registration");
        [regCV registerNib: nil forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"nibhdr"];
        expect(makeRaises(regCV, @"nibhdr", p00), "registerNib:nil removes supplementary nib registration");
    }

    suppViewsMade = 0; suppViewsReused = 0; suppViewsDeallocated = 0;
    NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];

    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
                                                    styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered
                                                        defer: NO] autorelease];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    NSCollectionView *cv = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    SuppTestLayout *layout = [[[SuppTestLayout alloc] init] autorelease];
    layout->includeSupplementary = YES;
    SuppDataSource *ds = [[[SuppDataSource alloc] init] autorelease];

    cv.collectionViewLayout = layout;
    [cv registerClass: [TestItem class] forItemWithIdentifier: @"item"];
    [cv registerClass: [TestSuppView class] forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"hdr"];
    [cv registerClass: [TestSuppView class] forSupplementaryViewOfKind: NSCollectionElementKindSectionFooter withIdentifier: @"ftr"];

    cv.dataSource = ds;
    scroll.documentView = cv;
    [window.contentView addSubview: scroll];
    [cv reloadData];
    [cv layoutSubtreeIfNeeded];

    expect([ds->createdHeaders count] == 1 && [ds->createdFooters count] == 1 && suppViewsMade == 2,
           "initial visible rect creates only section 0 header and footer (%lu, %lu, made=%lu)",
           (unsigned long) [ds->createdHeaders count], (unsigned long) [ds->createdFooters count], (unsigned long) suppViewsMade);
    TestSuppView *hdr0 = [ds->createdHeaders objectAtIndex: 0];
    TestSuppView *ftr0 = [ds->createdFooters objectAtIndex: 0];
    expect([hdr0 superview] == cv && NSEqualRects(hdr0.frame, NSMakeRect(0, 0, 200, 30)) && hdr0->appliedAttributesCount >= 1,
           "header 0 attached at expected frame %s with applyLayoutAttributes:", [NSStringFromRect(hdr0.frame) UTF8String]);
    expect([ftr0 superview] == cv && NSEqualRects(ftr0.frame, NSMakeRect(0, 170, 200, 25)),
           "footer 0 attached at expected frame %s", [NSStringFromRect(ftr0.frame) UTF8String]);
    NSView *item0View = [[cv itemAtIndexPath: p00] view];
    NSArray *subs = [cv subviews];
    expect([subs indexOfObjectIdenticalTo: hdr0] > [subs indexOfObjectIdenticalTo: item0View],
           "higher zIndex supplementary view is sorted above item view");

    NSClipView *clip = (NSClipView *) [cv superview];
    [clip scrollToPoint: NSMakePoint(0, 220)];
    [scroll reflectScrolledClipView: clip];
    [cv layoutSubtreeIfNeeded];

    expect([hdr0 superview] == cv && NSEqualRects(hdr0.frame, NSMakeRect(0, 220, 200, 30)),
           "scrolled section 0 header recycled to section 1 at %s", [NSStringFromRect(hdr0.frame) UTF8String]);
    expect([ftr0 superview] == cv && NSEqualRects(ftr0.frame, NSMakeRect(0, 390, 200, 25)),
           "scrolled section 0 footer recycled to section 1 at %s", [NSStringFromRect(ftr0.frame) UTF8String]);
    expect(suppViewsReused >= 2 && [ds->createdHeaders count] == 2 && [ds->createdHeaders objectAtIndex: 1] == hdr0,
           "prepareForReuse called and same header instance reused across scroll");

    NSUInteger callbacksBeforeReload = ds->suppCallbacks, reusedBeforeReload = suppViewsReused;
    [cv reloadData];
    expect([hdr0 superview] == nil && [ftr0 superview] == nil,
           "reloadData detaches shown supplementary views immediately");
    [cv layoutSubtreeIfNeeded];
    expect(ds->suppCallbacks > callbacksBeforeReload && suppViewsReused > reusedBeforeReload && [ds->createdHeaders lastObject] == hdr0,
           "reloadData recycles queued header instance");

    // Replacing class registration while hdr0 is shown must discard old instance instead of poisoning reuse queue
    [cv registerClass: [AltSuppView class] forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"hdr"];
    [cv reloadData];
    [cv layoutSubtreeIfNeeded];
    expect([[ds->createdHeaders lastObject] isKindOfClass: [AltSuppView class]] && [hdr0 superview] == nil,
           "re-registering class discards shown view of old class on reload");
    [cv registerClass: [TestSuppView class] forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"hdr"];

    // setCollectionViewLayout: detaches shown supplementary views
    SuppTestLayout *layout2 = [[[SuppTestLayout alloc] init] autorelease];
    layout2->includeSupplementary = NO;
    cv.collectionViewLayout = layout2;
    [cv layoutSubtreeIfNeeded];
    expect([ftr0 superview] == nil && [[ds->createdHeaders lastObject] superview] == nil,
           "setCollectionViewLayout: detaches stale supplementary views");

    [ds->createdHeaders removeAllObjects];
    [ds->createdFooters removeAllObjects];
    [scroll removeFromSuperview];
    [window close];
    [inner drain];
    expect(suppViewsDeallocated == 2, "both supplementary views deallocated when collection view tears down (%lu)",
           (unsigned long) suppViewsDeallocated);
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    test_keyed_unarchiving();
    test_archive_made_on_macos();
    test_supplementary_views_and_recycling();
    [pool drain];
    if (failures) { printf("FAILED %d\n", failures); return 1; }
    printf("ALL PASSED\n");
    return 0;
}
