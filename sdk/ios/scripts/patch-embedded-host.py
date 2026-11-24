"""Adapt only the disposable fixed upstream checkout for the embedded editor."""
from pathlib import Path

root = Path.home() / 'collabora-build/src/online-6c172ae'

def replace(relative, start, end, replacement, marker):
    path = root / relative
    text = path.read_text()
    if marker in text:
        return
    first = text.index(start)
    last = text.index(end, first)
    backup = path.with_name(path.name + '.pre-embedded')
    if not backup.exists():
        backup.write_text(text)
    path.write_text(text[:first] + replacement + text[last:])

replace('ios/Mobile/CODocument.mm',
        '    NSURL *copyFileDirectory =', '    NSURL *url =',
        '    // CE_EMBEDDED_WORKSPACE: the bridge supplied an isolated writable copy.\n'
        '    copyFileURL = self.fileURL;\n\n', 'CE_EMBEDDED_WORKSPACE')
replace('ios/Mobile/DocumentViewController.mm',
        '    if (![[NSFileManager defaultManager] removeItemAtURL:self.document->copyFileURL',
        '    // The dismissViewControllerAnimated',
        '    // CE_RETAIN_WORKSPACE: exports/recovery belong to the host session manager.\n\n',
        'CE_RETAIN_WORKSPACE')
replace('kit/ChildSession.cpp',
        '                    CODocument* document =\n                        DocumentData::get(_docManager->getMobileAppDocId()).coDocument;',
        '#elif defined(__ANDROID__)',
        '                    // CE_DIRECT_SAVE: engine already saved the writable session URL.\n'
        '                    // Keep it for bridge export; do not asynchronously overwrite/delete it.\n',
        'CE_DIRECT_SAVE')
replace('ios/Mobile/CODocument.mm',
        '    NSURL *url = [[NSBundle mainBundle] URLForResource:@"cool" withExtension:@"html"];',
        '    NSURLComponents *components =',
        '    // CE_RESOURCE_BUNDLE: executable Web resources stay inside the signed app.\n'
        '    const char *resourceRoot = getenv("COLLABORA_RESOURCE_ROOT");\n'
        '    if (!resourceRoot) return NO;\n'
        '    NSURL *url = [[NSURL URLWithString:[NSString stringWithUTF8String:resourceRoot]] URLByAppendingPathComponent:@"cool.html"];\n'
        '    if (![[NSFileManager defaultManager] fileExistsAtPath:url.path]) return NO;\n',
        'CE_RESOURCE_BUNDLE')
print('Embedded host patches applied; originals retained as .pre-embedded')

replace('kit/Kit.cpp',
        '                    int dummy;\n                    loKit->runLoop(pollCallback, wakeCallback, &dummy);',
        '                }).detach();\n}\n\n#endif // IOS',
        '                    // CE_EMBEDDED_RUNLOOP: report failure without aborting the host.\n'
        '                    try {\n'
        '                        int dummy = 0;\n'
        '                        loKit->runLoop(pollCallback, wakeCallback, &dummy);\n'
        '                    } catch (const std::exception& error) {\n'
        '                        NSLog(@"Collabora run loop failed: %s", error.what());\n'
        '                    } catch (...) {\n'
        '                        NSLog(@"Collabora run loop failed");\n'
        '                    }\n'
        '                    dispatch_async(dispatch_get_main_queue(), ^{\n'
        '                        [[NSNotificationCenter defaultCenter] postNotificationName:@"CollaboraEngineStopped" object:nil];\n'
        '                    });\n',
        'CE_EMBEDDED_RUNLOOP')
