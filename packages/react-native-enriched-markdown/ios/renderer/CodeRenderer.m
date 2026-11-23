#import "CodeRenderer.h"
#import "CodeBackground.h"
#import "ENRMUIKit.h"
#import "FontUtils.h"
#import "MarkdownASTNode.h"
#import "RenderContext.h"
#import "RendererFactory.h"
#import "StyleConfig.h"
#import <React/RCTFont.h>

@implementation CodeRenderer

- (void)renderNodeContent:(MarkdownASTNode *)node
                     into:(NSMutableAttributedString *)output
                  context:(RenderContext *)context
{

  BlockStyle *blockStyle = [context getBlockStyle];

  RCTUIColor *codeColor = _config.codeColor;

  UIFont *blockFont = cachedFontFromBlockStyle(blockStyle, context);

  UIFontDescriptorSymbolicTraits traits = blockFont.fontDescriptor.symbolicTraits;
  UIFontWeight weight = (traits & UIFontDescriptorTraitBold) ? UIFontWeightBold : UIFontWeightRegular;

  CGFloat codeFontSize = _config.codeFontSize > 0 ? _config.codeFontSize : blockStyle.fontSize;

  // Both sizes above are unscaled; apply the same multiplier as the surrounding block font.
  CGFloat fontScale = context.allowFontScaling ? RCTFontSizeMultiplierWithMax(context.maxFontSizeMultiplier) : 1.0;

  NSString *codeFontFamily = _config.codeFontFamily;
  UIFont *codeFont;
  if (codeFontFamily.length > 0) {
    NSString *weightStr = (weight == UIFontWeightBold) ? @"bold" : nil;
    codeFont = [ENRMFont updateFont:nil
                         withFamily:codeFontFamily
                               size:@(codeFontSize)
                             weight:weightStr
                              style:nil
                            variant:nil
                    scaleMultiplier:fontScale];
  } else {
    codeFont = [UIFont monospacedSystemFontOfSize:codeFontSize * fontScale weight:weight];
  }

  NSUInteger start = output.length;

  [_rendererFactory renderChildrenOfNode:node into:output context:context];

  NSRange range = [RenderContext rangeForRenderedContent:output start:start];
  if (range.length > 0) {
    NSDictionary *existingAttributes = [output attributesAtIndex:start effectiveRange:NULL];
    NSMutableDictionary *codeAttributes = [existingAttributes ?: @{} mutableCopy];

    codeAttributes[NSFontAttributeName] = codeFont;
    if (codeColor) {
      codeAttributes[NSForegroundColorAttributeName] = codeColor;
    }
    codeAttributes[CodeAttributeName] = @YES;

    // Store block line height directly for CodeBackground to use
    codeAttributes[@"BlockLineHeight"] = @(UIFontLineHeight(blockFont));

    [output setAttributes:codeAttributes range:range];

    // Kerning, not padding characters, makes room for the background's horizontal padding,
    // so copied text stays exactly the span's content.
    CGFloat padding = _config.codePaddingHorizontal;
    if (padding > 0) {
      [output addAttribute:NSKernAttributeName value:@(padding) range:NSMakeRange(NSMaxRange(range) - 1, 1)];
      if (range.location > 0 && [output.string characterAtIndex:range.location - 1] != '\n') {
        NSNumber *kern = [output attribute:NSKernAttributeName atIndex:range.location - 1 effectiveRange:NULL];
        [output addAttribute:NSKernAttributeName
                       value:@(kern.doubleValue + padding)
                       range:NSMakeRange(range.location - 1, 1)];
      }
    }
  }
}

@end
