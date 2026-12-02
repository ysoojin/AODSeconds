#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <string.h>
#import <math.h>

static NSTimer *refreshTimer;
static NSTimeInterval lastSecond=-1;
static NSUInteger ticks=0;
static BOOL failed=NO;
static NSString *const settingsPath=@"/var/mobile/Media/DesignerSeconds-settings.plist";
static NSString *const logPath=@"/var/mobile/Media/DesignerSeconds-diagnostic.txt";

static void logLine(NSString *line) {
    NSString *s=[NSString stringWithFormat:@"%@ %@\n",[NSDate date],line];
    NSFileHandle *f=[NSFileHandle fileHandleForWritingAtPath:logPath];
    if(f) { [f seekToEndOfFile]; [f writeData:[s dataUsingEncoding:NSUTF8StringEncoding]]; [f closeFile]; }
    else [s writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
static BOOL signature(Class cls, SEL sel, const char *type) {
    Method m=cls?class_getInstanceMethod(cls,sel):NULL;
    return m && strcmp(method_getTypeEncoding(m),type)==0;
}
static id getObject(id obj, SEL sel) {
    if(!obj || !signature(object_getClass(obj),sel,"@16@0:8")) return nil;
    return ((id(*)(id,SEL))objc_msgSend)(obj,sel);
}
static BOOL visibleView(id obj) {
    if(![obj isKindOfClass:[UIView class]]) return NO;
    UIView *view=obj;
    if(!view.window) return NO;
    for(UIView *v=view;v;v=v.superview) if(v.hidden || v.alpha<0.01) return NO;
    return YES;
}
static BOOL lockedIfKnown(void) {
    Class cls=objc_getClass("SBLockScreenManager");
    id manager=getObject((id)cls,sel_registerName("sharedInstance"));
    SEL sel=sel_registerName("isUILocked");
    if(!manager) return YES;
    Class c=object_getClass(manager);
    if(signature(c,sel,"B16@0:8") || signature(c,sel,"c16@0:8")) return ((BOOL(*)(id,SEL))objc_msgSend)(manager,sel);
    return YES;
}
static void refresh(void) {
    if(failed || ![NSThread isMainThread]) return;
    @try {
        if(!lockedIfKnown() || [UIScreen mainScreen].brightness<=0.0) return;
        NSProcessInfo *info=[NSProcessInfo processInfo];
        if(info.thermalState>=NSProcessInfoThermalStateSerious) return;
        Class cls=objc_getClass("DesignerController");
        if(!cls) return;
        SEL update=sel_registerName("updateEverySecond");
        if(!signature(cls,update,"v16@0:8")) return;
        id controller=getObject((id)cls,sel_registerName("sharedInstance"));
        if(!controller || !visibleView(getObject(controller,sel_registerName("designerView")))) return;
        id entries=getObject(controller,sel_registerName("updateEverySecondArray"));
        if(![entries isKindOfClass:[NSArray class]] || [entries count]==0) return;
        NSTimeInterval second=floor([[NSDate date] timeIntervalSince1970]);
        if(second==lastSecond) return;
        lastSecond=second;
        ((void(*)(id,SEL))objc_msgSend)(controller,update);
        if(++ticks<=5 || ticks%120==0) logLine([NSString stringWithFormat:@"NATIVE UPDATE ticks=%lu entries=%lu",(unsigned long)ticks,(unsigned long)[entries count]]);
    } @catch(NSException *e) {
        failed=YES;
        [refreshTimer invalidate];
        refreshTimer=nil;
        logLine([NSString stringWithFormat:@"Stopped after exception: %@",e.name]);
    }
}
%ctor {
    @autoreleasepool {
        NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:settingsPath];
        if(prefs[@"Enabled"] && ![prefs[@"Enabled"] boolValue]) return;
        [@"DesignerSeconds 0.1.0\n" writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{
            refreshTimer=[NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer){ refresh(); }];
            refreshTimer.tolerance=0.025;
            [[NSRunLoop mainRunLoop] addTimer:refreshTimer forMode:NSRunLoopCommonModes];
            logLine(@"Timer installed; waiting for visible Designer lock screen");
        });
    }
}
