// No-op exports of Swift-mangled AppKit symbols that SwiftUI binds. They are plain C functions (the build force-includes Foundation, so the file is .m) so AppKit need not
// import SwiftUI. The asm labels carry the Mach-O leading underscore explicitly.

// static (extension in AppKit):__C.NSGlassEffectView.Legibility.apply(to: inout SwiftUI.EnvironmentValues) -> ()
// Darling has no glass effect, so there is nothing to apply. Arguments are ignored (GUESS: one inout pointer).
__attribute__((visibility("default"), used))
void NSGlassEffectViewLegibilityApplyTo(void *environmentValues)
    __asm__("_$sSo17NSGlassEffectViewC6AppKitE10LegibilityO5apply2toy7SwiftUI17EnvironmentValuesVz_tFZ");
void NSGlassEffectViewLegibilityApplyTo(void *environmentValues) { (void)environmentValues; }

// (extension in AppKit):__C.NSTableView._appIntentsDataSourcePayloadProvider.setter :
//   UIIntelligenceSupport.IntelligenceAppIntentsDataSourcePayloadProviding?
// Drops the value. GUESS: Swift passes the new value owned (+1), so it leaks; releasing an existential from C is not attempted.
__attribute__((visibility("default"), used))
void NSTableViewAppIntentsPayloadProviderSetter(void *a, void *b, void *c)
    __asm__("_$sSo11NSTableViewC6AppKitE36_appIntentsDataSourcePayloadProvider21UIIntelligenceSupport012IntelligencecfghI9Providing_pSgvs");
void NSTableViewAppIntentsPayloadProviderSetter(void *a, void *b, void *c) { (void)a; (void)b; (void)c; }
