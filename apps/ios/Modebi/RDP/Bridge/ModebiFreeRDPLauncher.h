#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface ModebiFreeRDPLauncher : NSObject

+ (BOOL)presentFromViewController:(UIViewController *)presentingViewController
                      displayName:(NSString *)displayName
                              host:(NSString *)host
                              port:(NSInteger)port
                          username:(NSString *)username
                          password:(NSString *)password
                             width:(NSInteger)width
                            height:(NSInteger)height
                          security:(NSInteger)security
                             error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
