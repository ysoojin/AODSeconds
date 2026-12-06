#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
static NSString *const settingsPath=@"/var/mobile/Media/AODSeconds-settings.plist";
@interface AODSecondsSettingsController : PSListController
@end
@implementation AODSecondsSettingsController
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers=[self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}
- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:settingsPath];
    return prefs[@"Enabled"] ?: @YES;
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSMutableDictionary *prefs=[[NSDictionary dictionaryWithContentsOfFile:settingsPath] mutableCopy] ?: [NSMutableDictionary dictionary];
    prefs[@"Enabled"]=@([value boolValue]);
    if(![prefs writeToFile:settingsPath atomically:YES]){
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"AODSeconds" message:@"설정을 저장하지 못했습니다." preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"확인" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}
@end
