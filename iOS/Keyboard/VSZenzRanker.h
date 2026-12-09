#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Confine a ranker to one serial worker. No text is retained between calls.
@interface VSZenzRanker : NSObject
- (nullable instancetype)initWithModelPath:(NSString *)path;
- (nullable NSString *)preferredForPrompt:(NSString *)prompt candidates:(NSArray<NSString *> *)candidates;
@end
NS_ASSUME_NONNULL_END
