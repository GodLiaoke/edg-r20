#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
BOOL DOSakuraPrepareResume(NSError **error);
int DOSakuraResumeMain(const char *expectedBoot);
void DOSakuraAcknowledgeResume(void);
#ifdef __cplusplus
}
#endif
