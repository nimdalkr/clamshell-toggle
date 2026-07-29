#import <Cocoa/Cocoa.h>

static NSString * const ClamshellErrorDomain = @"kr.nimdal.ClamshellToggle";
static NSString * const SudoersPath = @"/private/etc/sudoers.d/clamshell-toggle-nimdal";
static NSString * const LegacySudoersPath = @"/private/etc/sudoers.d/kr.nimdal.ClamshellToggle";
static NSString * const LaunchAgentName = @"kr.nimdal.ClamshellToggle.plist";
static NSString * const ShowMenuNotification = @"kr.nimdal.ClamshellToggle.showMenu";

static NSError *ClamshellError(NSString *description) {
    NSString *message = description.length > 0 ? description : @"알 수 없는 오류가 발생했습니다.";
    return [NSError errorWithDomain:ClamshellErrorDomain
                              code:1
                          userInfo:@{NSLocalizedDescriptionKey: message}];
}

static NSDictionary<NSString *, id> *RunCommand(NSString *executable, NSArray<NSString *> *arguments) {
    NSTask *task = [[NSTask alloc] init];
    NSPipe *pipe = [NSPipe pipe];
    task.executableURL = [NSURL fileURLWithPath:executable];
    task.arguments = arguments;
    task.standardOutput = pipe;
    task.standardError = pipe;

    NSError *runError = nil;
    if (![task launchAndReturnError:&runError]) {
        return @{@"status": @(-1), @"output": runError.localizedDescription ?: @""};
    }

    [task waitUntilExit];
    NSData *data = [pipe.fileHandleForReading readDataToEndOfFile];
    NSString *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
    return @{@"status": @(task.terminationStatus), @"output": output};
}

static BOOL CommandSucceeded(NSDictionary<NSString *, id> *result) {
    return [result[@"status"] intValue] == 0;
}

static NSString *CommandOutput(NSDictionary<NSString *, id> *result) {
    return [result[@"output"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static BOOL SleepIsDisabled(NSString *pmsetOutput) {
    __block BOOL disabled = NO;
    __block BOOL found = NO;

    [pmsetOutput enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSArray<NSString *> *parts = [trimmed componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSMutableArray<NSString *> *tokens = [NSMutableArray array];
        for (NSString *part in parts) {
            if (part.length > 0) {
                [tokens addObject:part];
            }
        }

        if (tokens.count >= 2 && [tokens[0] isEqualToString:@"SleepDisabled"]) {
            disabled = [tokens[1] isEqualToString:@"1"];
            found = YES;
            *stop = YES;
        }
    }];

    return found ? disabled : NO;
}

static BOOL ReadBatterySleepDisabled(BOOL *disabled, NSError **error) {
    NSDictionary<NSString *, id> *result = RunCommand(@"/usr/bin/pmset", @[@"-g"]);
    if (!CommandSucceeded(result)) {
        if (error) {
            *error = ClamshellError(CommandOutput(result));
        }
        return NO;
    }

    if (disabled) {
        *disabled = SleepIsDisabled(result[@"output"]);
    }
    return YES;
}

static NSString *ValidatedUserName(NSError **error) {
    NSString *userName = NSUserName();
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
                               @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"];

    if (userName.length == 0 ||
        [userName rangeOfCharacterFromSet:allowed.invertedSet].location != NSNotFound) {
        if (error) {
            *error = ClamshellError(@"현재 macOS 사용자 이름을 안전하게 확인하지 못했습니다.");
        }
        return nil;
    }
    return userName;
}

static NSString *AppleScriptLiteral(NSString *value) {
    NSString *escaped = [value stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"];
    escaped = [escaped stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""];
    escaped = [escaped stringByReplacingOccurrencesOfString:@"\r" withString:@"\\r"];
    escaped = [escaped stringByReplacingOccurrencesOfString:@"\n" withString:@"\\n"];
    return [NSString stringWithFormat:@"\"%@\"", escaped];
}

static BOOL InstallRestrictedPrivilege(NSError **error) {
    NSError *userError = nil;
    NSString *userName = ValidatedUserName(&userError);
    if (!userName) {
        if (error) {
            *error = userError;
        }
        return NO;
    }

    NSString *sudoersContents = [NSString stringWithFormat:
        @"%@ ALL=(root) NOPASSWD: /usr/bin/pmset -b disablesleep 0\n"
         "%@ ALL=(root) NOPASSWD: /usr/bin/pmset -b disablesleep 1\n",
        userName, userName];
    NSString *encoded = [[sudoersContents dataUsingEncoding:NSUTF8StringEncoding]
        base64EncodedStringWithOptions:0];
    NSString *shellCommand = [@[
        @"set -e",
        @"umask 077",
        @"temporary_file=$(/usr/bin/mktemp '/private/tmp/clamshell-toggle-sudoers.XXXXXX')",
        @"trap '/bin/rm -f \"$temporary_file\"' EXIT HUP INT TERM",
        [NSString stringWithFormat:@"/bin/echo '%@' | /usr/bin/base64 -D > \"$temporary_file\"", encoded],
        @"/usr/sbin/chown root:wheel \"$temporary_file\"",
        @"/bin/chmod 0440 \"$temporary_file\"",
        @"/usr/sbin/visudo -cf \"$temporary_file\" >/dev/null",
        [NSString stringWithFormat:@"/bin/mv -f \"$temporary_file\" '%@'", SudoersPath],
        @"trap - EXIT HUP INT TERM",
        [NSString stringWithFormat:@"/bin/rm -f '%@'", LegacySudoersPath]
    ] componentsJoinedByString:@"; "];

    NSString *prompt = @"Clamshell Toggle이 두 개의 pmset 명령만 실행할 수 있도록 처음 한 번 권한을 설정합니다.";
    NSString *source = [NSString stringWithFormat:
        @"do shell script %@ with administrator privileges with prompt %@",
        AppleScriptLiteral(shellCommand), AppleScriptLiteral(prompt)];
    NSDictionary<NSString *, id> *result = RunCommand(@"/usr/bin/osascript", @[@"-e", source]);

    if (!CommandSucceeded(result)) {
        if (error) {
            NSString *message = CommandOutput(result);
            *error = ClamshellError(message.length > 0 ? message : @"관리자 권한 설정이 취소되었습니다.");
        }
        return NO;
    }
    return YES;
}

static BOOL ApplyBatterySleepDisabled(BOOL disabled, BOOL reinstallPrivilege, NSError **error) {
    if (reinstallPrivilege && !InstallRestrictedPrivilege(error)) {
        return NO;
    }

    NSString *value = disabled ? @"1" : @"0";
    NSArray<NSString *> *arguments = @[@"-n", @"/usr/bin/pmset", @"-b", @"disablesleep", value];
    NSDictionary<NSString *, id> *result = RunCommand(@"/usr/bin/sudo", arguments);

    if (!CommandSucceeded(result)) {
        if (!InstallRestrictedPrivilege(error)) {
            return NO;
        }
        result = RunCommand(@"/usr/bin/sudo", arguments);
    }

    if (!CommandSucceeded(result)) {
        if (error) {
            NSString *message = CommandOutput(result);
            *error = ClamshellError(message.length > 0 ? message : @"pmset 명령을 실행하지 못했습니다.");
        }
        return NO;
    }

    BOOL verified = NO;
    if (!ReadBatterySleepDisabled(&verified, error)) {
        return NO;
    }
    if (verified != disabled) {
        if (error) {
            *error = ClamshellError(@"설정을 적용했지만 변경된 상태를 확인하지 못했습니다.");
        }
        return NO;
    }
    return YES;
}

static BOOL RemoveRestrictedPrivilege(NSError **error) {
    NSString *shellCommand = [NSString stringWithFormat:
        @"/bin/rm -f '%@' '%@'", SudoersPath, LegacySudoersPath];
    NSString *prompt = @"Clamshell Toggle의 제한된 pmset 권한을 제거합니다.";
    NSString *source = [NSString stringWithFormat:
        @"do shell script %@ with administrator privileges with prompt %@",
        AppleScriptLiteral(shellCommand), AppleScriptLiteral(prompt)];
    NSDictionary<NSString *, id> *result = RunCommand(@"/usr/bin/osascript", @[@"-e", source]);

    if (!CommandSucceeded(result)) {
        if (error) {
            *error = ClamshellError(CommandOutput(result));
        }
        return NO;
    }
    return YES;
}

static NSString *LaunchAgentPath(void) {
    NSString *launchAgentsDirectory = [NSHomeDirectory()
        stringByAppendingPathComponent:@"Library/LaunchAgents"];
    return [launchAgentsDirectory stringByAppendingPathComponent:LaunchAgentName];
}

static BOOL LoginLaunchIsEnabled(void) {
    return [NSFileManager.defaultManager fileExistsAtPath:LaunchAgentPath()];
}

static BOOL SetLoginLaunchEnabled(BOOL enabled, NSError **error) {
    NSFileManager *fileManager = NSFileManager.defaultManager;
    NSString *path = LaunchAgentPath();

    if (!enabled) {
        if (![fileManager fileExistsAtPath:path]) {
            return YES;
        }
        return [fileManager removeItemAtPath:path error:error];
    }

    NSString *directory = path.stringByDeletingLastPathComponent;
    if (![fileManager createDirectoryAtPath:directory
                withIntermediateDirectories:YES
                                 attributes:nil
                                      error:error]) {
        return NO;
    }

    NSString *executable = NSBundle.mainBundle.executablePath;
    if (executable.length == 0) {
        if (error) {
            *error = ClamshellError(@"앱 실행 파일 경로를 확인하지 못했습니다.");
        }
        return NO;
    }

    NSDictionary<NSString *, id> *propertyList = @{
        @"Label": @"kr.nimdal.ClamshellToggle",
        @"ProgramArguments": @[executable],
        @"RunAtLoad": @YES,
        @"ProcessType": @"Interactive"
    };
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:propertyList
                                                              format:NSPropertyListXMLFormat_v1_0
                                                             options:0
                                                               error:error];
    if (!data) {
        return NO;
    }
    return [data writeToFile:path options:NSDataWritingAtomic error:error];
}

static NSImage *LaptopStatusImage(BOOL open) {
    NSSize size = NSMakeSize(18, 18);
    NSString *description = open ? @"열린 노트북 · 클램쉘 모드 켬" : @"닫힌 노트북 · 클램쉘 모드 끔";
    NSImage *image = [NSImage imageWithSize:size
                                   flipped:NO
                            drawingHandler:^BOOL(NSRect destinationRect) {
        (void)destinationRect;
        [NSColor.blackColor setStroke];
        [NSColor.blackColor setFill];

        if (open) {
            NSBezierPath *screen = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(3.5, 6.25, 11, 8.25)
                                                                   xRadius:1.35
                                                                   yRadius:1.35];
            screen.lineWidth = 1.45;
            [screen stroke];

            NSBezierPath *base = [NSBezierPath bezierPath];
            [base moveToPoint:NSMakePoint(3.4, 5.35)];
            [base lineToPoint:NSMakePoint(14.6, 5.35)];
            [base lineToPoint:NSMakePoint(16.2, 3.65)];
            [base lineToPoint:NSMakePoint(1.8, 3.65)];
            [base closePath];
            [base fill];
        } else {
            NSBezierPath *lid = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(2.75, 5.75, 12.5, 6.5)
                                                                xRadius:1.6
                                                                yRadius:1.6];
            lid.lineWidth = 1.45;
            [lid stroke];

            NSBezierPath *notch = [NSBezierPath bezierPath];
            notch.lineWidth = 1.35;
            notch.lineCapStyle = NSLineCapStyleRound;
            [notch moveToPoint:NSMakePoint(7.1, 6.45)];
            [notch lineToPoint:NSMakePoint(10.9, 6.45)];
            [notch stroke];
        }
        return YES;
    }];
    image.template = YES;
    image.accessibilityDescription = description;
    return image;
}

static NSImage *StatusSymbol(NSString *name, NSString *description) {
    NSImage *image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:description];
    NSImageSymbolConfiguration *configuration = [NSImageSymbolConfiguration
        configurationWithPointSize:13
                            weight:NSFontWeightMedium];
    image = [image imageWithSymbolConfiguration:configuration];
    image.template = YES;
    return image;
}

@interface ClamshellAppDelegate : NSObject <NSApplicationDelegate, NSMenuDelegate>
@property(nonatomic, strong) NSStatusItem *statusItem;
@property(nonatomic, strong) NSMenu *menu;
@property(nonatomic, assign) BOOL sleepDisabled;
@property(nonatomic, assign) BOOL busy;
@property(nonatomic, copy, nullable) NSString *lastError;
@end

@implementation ClamshellAppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

    self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    self.menu = [[NSMenu alloc] init];
    self.menu.delegate = self;
    self.menu.autoenablesItems = NO;

    NSStatusBarButton *button = self.statusItem.button;
    button.image = LaptopStatusImage(NO);
    button.imagePosition = NSImageOnly;
    button.title = @"";
    button.target = self;
    button.action = @selector(statusItemClicked:);
    [button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp];

    [NSDistributedNotificationCenter.defaultCenter
        addObserver:self
           selector:@selector(showMenuFromNotification:)
               name:ShowMenuNotification
             object:nil];
    [self registerLaunchAtLoginIfNeeded];
    [self refreshState];
}

- (void)showMenuFromNotification:(NSNotification *)notification {
    (void)notification;
    [self rebuildMenu];
    self.statusItem.menu = self.menu;
    [self.statusItem.button performClick:nil];
    self.statusItem.menu = nil;
}

- (void)registerLaunchAtLoginIfNeeded {
    if (LoginLaunchIsEnabled()) {
        return;
    }

    NSError *error = nil;
    if (!SetLoginLaunchEnabled(YES, &error)) {
        self.lastError = [NSString stringWithFormat:
                          @"로그인 자동 실행을 등록하지 못했습니다: %@",
                          error.localizedDescription];
    }
}

- (void)refreshState {
    NSError *error = nil;
    BOOL value = NO;
    if (ReadBatterySleepDisabled(&value, &error)) {
        self.sleepDisabled = value;
        if ([self.lastError containsString:@"상태를 읽"]) {
            self.lastError = nil;
        }
    } else {
        self.lastError = [NSString stringWithFormat:@"상태를 읽지 못했습니다: %@",
                          error.localizedDescription];
    }
    [self updateStatusItem];
}

- (void)updateStatusItem {
    NSStatusBarButton *button = self.statusItem.button;
    button.title = @"";
    if (self.busy) {
        button.image = StatusSymbol(@"ellipsis.circle", @"클램쉘 설정 변경 중");
        button.toolTip = @"클램쉘 설정을 변경하는 중입니다.";
    } else if (self.lastError) {
        button.image = StatusSymbol(@"exclamationmark.triangle", @"Clamshell Toggle 오류");
        button.toolTip = @"Clamshell Toggle 오류 — 오른쪽 클릭으로 확인";
    } else {
        button.image = LaptopStatusImage(self.sleepDisabled);
        button.toolTip = self.sleepDisabled
            ? @"클램쉘 절전 방지 켬 — 왼쪽 클릭으로 끄기"
            : @"클램쉘 절전 방지 끔 — 왼쪽 클릭으로 켜기";
    }
}

- (void)statusItemClicked:(id)sender {
    if (NSApp.currentEvent.type == NSEventTypeRightMouseUp) {
        [self refreshState];
        [self rebuildMenu];
        self.statusItem.menu = self.menu;
        [self.statusItem.button performClick:nil];
        self.statusItem.menu = nil;
    } else {
        [self toggleState];
    }
}

- (void)toggleState {
    if (self.busy) {
        return;
    }

    self.busy = YES;
    self.lastError = nil;
    [self updateStatusItem];
    __weak typeof(self) weakSelf = self;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        BOOL currentState = NO;
        BOOL success = ReadBatterySleepDisabled(&currentState, &error);
        BOOL desiredState = !currentState;
        if (success) {
            success = ApplyBatterySleepDisabled(desiredState, NO, &error);
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }

            strongSelf.busy = NO;
            if (success) {
                strongSelf.sleepDisabled = desiredState;
                strongSelf.lastError = nil;
                [strongSelf updateStatusItem];
            } else {
                strongSelf.lastError = error.localizedDescription;
                [strongSelf refreshState];
                [strongSelf presentError:error.localizedDescription];
            }
        });
    });
}

- (void)refreshStateFromMenu {
    [self refreshState];
}

- (void)reinstallPrivilegeFromMenu {
    if (self.busy) {
        return;
    }

    self.busy = YES;
    self.lastError = nil;
    [self updateStatusItem];
    __weak typeof(self) weakSelf = self;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        BOOL success = InstallRestrictedPrivilege(&error);

        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }

            strongSelf.busy = NO;
            if (success) {
                strongSelf.lastError = nil;
                [strongSelf refreshState];
            } else {
                strongSelf.lastError = error.localizedDescription;
                [strongSelf updateStatusItem];
                [strongSelf presentError:error.localizedDescription];
            }
        });
    });
}

- (void)toggleLaunchAtLogin {
    NSError *error = nil;
    BOOL success = SetLoginLaunchEnabled(!LoginLaunchIsEnabled(), &error);

    if (success) {
        self.lastError = nil;
    } else {
        self.lastError = [NSString stringWithFormat:
                          @"로그인 자동 실행 설정을 바꾸지 못했습니다: %@",
                          error.localizedDescription];
        [self presentError:self.lastError];
    }
    [self updateStatusItem];
}

- (void)quitApplication {
    [NSApp terminate:nil];
}

- (void)menuWillOpen:(NSMenu *)menu {
    [self rebuildMenu];
}

- (void)rebuildMenu {
    [self.menu removeAllItems];

    NSString *stateText;
    if (self.busy) {
        stateText = @"상태: 변경 중…";
    } else {
        stateText = self.sleepDisabled
            ? @"상태: ON · 절전 방지"
            : @"상태: OFF · 기본 절전";
    }
    NSMenuItem *stateItem = [[NSMenuItem alloc] initWithTitle:stateText action:nil keyEquivalent:@""];
    stateItem.enabled = NO;
    [self.menu addItem:stateItem];

    NSString *toggleTitle = self.sleepDisabled ? @"클램쉘 모드 끄기" : @"클램쉘 모드 켜기";
    NSMenuItem *toggleItem = [[NSMenuItem alloc] initWithTitle:toggleTitle
                                                       action:@selector(toggleState)
                                                keyEquivalent:@""];
    toggleItem.target = self;
    toggleItem.enabled = !self.busy;
    [self.menu addItem:toggleItem];

    NSMenuItem *refreshItem = [[NSMenuItem alloc] initWithTitle:@"현재 상태 새로고침"
                                                         action:@selector(refreshStateFromMenu)
                                                  keyEquivalent:@"r"];
    refreshItem.target = self;
    refreshItem.enabled = !self.busy;
    [self.menu addItem:refreshItem];

    [self.menu addItem:NSMenuItem.separatorItem];

    NSMenuItem *scopeItem = [[NSMenuItem alloc] initWithTitle:@"요청한 pmset -b 명령 적용"
                                                       action:nil
                                                keyEquivalent:@""];
    scopeItem.enabled = NO;
    [self.menu addItem:scopeItem];

    NSMenuItem *loginItem = [[NSMenuItem alloc] initWithTitle:@"로그인 시 자동 실행"
                                                       action:@selector(toggleLaunchAtLogin)
                                                keyEquivalent:@""];
    loginItem.target = self;
    loginItem.state = LoginLaunchIsEnabled()
        ? NSControlStateValueOn
        : NSControlStateValueOff;
    [self.menu addItem:loginItem];

    NSMenuItem *privilegeItem = [[NSMenuItem alloc] initWithTitle:@"관리자 권한 다시 설정…"
                                                           action:@selector(reinstallPrivilegeFromMenu)
                                                    keyEquivalent:@""];
    privilegeItem.target = self;
    privilegeItem.enabled = !self.busy;
    [self.menu addItem:privilegeItem];

    if (self.lastError) {
        [self.menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *errorItem = [[NSMenuItem alloc]
            initWithTitle:[NSString stringWithFormat:@"오류: %@", self.lastError]
                   action:nil
            keyEquivalent:@""];
        errorItem.enabled = NO;
        [self.menu addItem:errorItem];
    }

    [self.menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Clamshell Toggle 종료"
                                                      action:@selector(quitApplication)
                                               keyEquivalent:@"q"];
    quitItem.target = self;
    [self.menu addItem:quitItem];
}

- (void)presentError:(NSString *)message {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = @"Clamshell Toggle";
    alert.informativeText = message;
    [alert addButtonWithTitle:@"확인"];
    [alert runModal];
}

@end

static BOOL RunCommandLineModeIfRequested(void) {
    NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
    if (arguments.count < 2) {
        return NO;
    }

    NSString *command = arguments[1];
    NSError *error = nil;

    if ([command isEqualToString:@"--status"]) {
        BOOL disabled = NO;
        if (!ReadBatterySleepDisabled(&disabled, &error)) {
            fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
            exit(1);
        }
        printf("%d\n", disabled ? 1 : 0);
        return YES;
    }

    if ([command isEqualToString:@"--set"]) {
        if (arguments.count != 3 ||
            (![@"0" isEqualToString:arguments[2]] && ![@"1" isEqualToString:arguments[2]])) {
            fprintf(stderr, "사용법: ClamshellToggle --set 0|1\n");
            exit(64);
        }

        BOOL disabled = [arguments[2] isEqualToString:@"1"];
        if (!ApplyBatterySleepDisabled(disabled, NO, &error)) {
            fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
            exit(1);
        }
        printf("%d\n", disabled ? 1 : 0);
        return YES;
    }

    if ([command isEqualToString:@"--install-privilege"]) {
        if (!InstallRestrictedPrivilege(&error)) {
            fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
            exit(1);
        }
        return YES;
    }

    if ([command isEqualToString:@"--remove-privilege"]) {
        if (!RemoveRestrictedPrivilege(&error)) {
            fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
            exit(1);
        }
        return YES;
    }

    if ([command isEqualToString:@"--unregister-login"]) {
        if (!SetLoginLaunchEnabled(NO, &error)) {
            fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
            exit(1);
        }
        return YES;
    }

    if ([command isEqualToString:@"--show-menu"]) {
        [NSDistributedNotificationCenter.defaultCenter postNotificationName:ShowMenuNotification
                                                                     object:nil
                                                                   userInfo:nil
                                                         deliverImmediately:YES];
        return YES;
    }

    return NO;
}

int main(int argc, const char *argv[]) {
    (void)argc;
    (void)argv;
    @autoreleasepool {
        if (RunCommandLineModeIfRequested()) {
            return 0;
        }

        NSApplication *application = NSApplication.sharedApplication;
        ClamshellAppDelegate *delegate = [[ClamshellAppDelegate alloc] init];
        application.delegate = delegate;
        [application run];
    }
    return 0;
}
