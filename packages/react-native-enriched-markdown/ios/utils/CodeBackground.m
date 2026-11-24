#import "CodeBackground.h"
#import "ENRMUIKit.h"
#import "RenderContext.h"
#import "TextViewLayoutManager.h"

NSString *const CodeAttributeName = @"Code";

static const CGFloat kCodeBackgroundBorderWidth = 0.5;

void ENRMEnumerateWholeRuns(NSAttributedString *text, NSString *name, NSRange range, void (^block)(NSRange run))
{
  NSRange all = NSMakeRange(0, text.length);
  [text enumerateAttribute:name
                   inRange:range
                   options:0
                usingBlock:^(id value, NSRange run, BOOL *stop) {
                  if (!value || run.length == 0)
                    return;
                  if (run.location == range.location || NSMaxRange(run) == NSMaxRange(range)) {
                    [text attribute:name atIndex:run.location longestEffectiveRange:&run inRange:all];
                  }
                  block(run);
                }];
}

@implementation CodeBackground {
  StyleConfig *_config;
}

- (instancetype)initWithConfig:(StyleConfig *)config
{
  self = [super init];
  if (self) {
    _config = config;
  }
  return self;
}

- (void)drawBackgroundsForGlyphRange:(NSRange)glyphsToShow
                       layoutManager:(NSLayoutManager *)layoutManager
                       textContainer:(NSTextContainer *)textContainer
                             atPoint:(CGPoint)origin
{
  RCTUIColor *backgroundColor = _config.codeBackgroundColor;
  if (!backgroundColor)
    return;

  NSTextStorage *textStorage = layoutManager.textStorage;
  NSRange charRange = [layoutManager characterRangeForGlyphRange:glyphsToShow actualGlyphRange:NULL];
  if (charRange.location == NSNotFound || charRange.length == 0)
    return;

  RCTUIColor *borderColor = _config.codeBorderColor;
  ENRMEnumerateWholeRuns(textStorage, CodeAttributeName, charRange, ^(NSRange range) {
    [self drawCodeBackgroundForRange:range
                       layoutManager:layoutManager
                       textContainer:textContainer
                             atPoint:origin
                     backgroundColor:backgroundColor
                         borderColor:borderColor];
  });
}

- (void)drawCodeBackgroundForRange:(NSRange)range
                     layoutManager:(NSLayoutManager *)layoutManager
                     textContainer:(NSTextContainer *)textContainer
                           atPoint:(CGPoint)origin
                   backgroundColor:(RCTUIColor *)backgroundColor
                       borderColor:(RCTUIColor *)borderColor
{
  NSRange glyphRange = [layoutManager glyphRangeForCharacterRange:range actualCharacterRange:NULL];
  if (glyphRange.location == NSNotFound || glyphRange.length == 0)
    return;

  CGFloat referenceHeight = [self findReferenceHeightForRange:range textStorage:layoutManager.textStorage];

  [layoutManager
      enumerateLineFragmentsForGlyphRange:glyphRange
                               usingBlock:^(CGRect rect, CGRect usedRect, NSTextContainer *tc, NSRange lineRange,
                                            BOOL *stop) {
                                 NSRange intersect = NSIntersectionRange(lineRange, glyphRange);
                                 if (intersect.length == 0)
                                   return;

                                 BOOL isFirst = (intersect.location == glyphRange.location);
                                 BOOL isLast = (NSMaxRange(intersect) == NSMaxRange(glyphRange));

                                 CGRect finalRect;
                                 if (isFirst || isLast) {
                                   // Precise bounds are only required for the start and end of the span
                                   CGRect textRect = [layoutManager boundingRectForGlyphRange:intersect
                                                                              inTextContainer:textContainer];
                                   finalRect = CGRectMake(textRect.origin.x + origin.x, textRect.origin.y + origin.y,
                                                          textRect.size.width, textRect.size.height);

                                   // For multi-line, extend the first line to the right edge of the fragment
                                   if (isFirst && !isLast) {
                                     finalRect.size.width =
                                         (usedRect.origin.x + usedRect.size.width + origin.x) - finalRect.origin.x;
                                   }
                                 } else {
                                   // OPTIMIZATION: Middle lines use the usedRect of the fragment directly
                                   finalRect = CGRectMake(usedRect.origin.x + origin.x, usedRect.origin.y + origin.y,
                                                          usedRect.size.width, usedRect.size.height);
                                 }

                                 // CodeRenderer kerns this much space outside the span's ends. The glyph
                                 // bounds already take in the last glyph's kern, so only the start widens.
                                 // At a line start nothing reserves that space, so the chip stops at the
                                 // view's edge rather than being clipped there.
                                 if (isFirst) {
                                   CGFloat padding =
                                       MIN(self->_config.codePaddingHorizontal, MAX(finalRect.origin.x - origin.x, 0));
                                   finalRect.origin.x -= padding;
                                   finalRect.size.width += padding;
                                 }

                                 CGFloat paddingVertical = self->_config.codePaddingVertical;
                                 UIFont *font =
                                     paddingVertical >= 0
                                         ? [layoutManager.textStorage
                                                    attribute:NSFontAttributeName
                                                      atIndex:[layoutManager
                                                                  characterIndexForGlyphAtIndex:intersect.location]
                                               effectiveRange:NULL]
                                         : nil;
                                 if (font) {
                                   // Hug the code's font on its baseline rather than filling the line, so
                                   // chips on consecutive lines keep a gap. The glyph location already
                                   // carries the block's baseline offset.
                                   CGFloat baseline = rect.origin.y + origin.y +
                                                      [layoutManager locationForGlyphAtIndex:intersect.location].y;
                                   finalRect.origin.y = baseline - font.ascender - paddingVertical;
                                   finalRect.size.height = font.ascender - font.descender + 2 * paddingVertical;
                                 } else if (finalRect.size.height < referenceHeight) {
                                   // Ensure consistent height and no gaps
                                   finalRect.size.height = referenceHeight;
                                 }

                                 // A streaming effect's characters take their box with them.
                                 CGFloat visibility = 1;
                                 if ([layoutManager isKindOfClass:[TextViewLayoutManager class]]) {
                                   NSRange characters = [layoutManager characterRangeForGlyphRange:intersect
                                                                                  actualGlyphRange:NULL];
                                   visibility = [(TextViewLayoutManager *)layoutManager
                                       visibilityOfCharactersInRange:characters];
                                 }
                                 if (visibility <= 0) {
                                   return;
                                 }
                                 CGContextRef context = UIGraphicsGetCurrentContext();
                                 CGContextSaveGState(context);
                                 CGContextSetAlpha(context, visibility);
                                 [self drawBackgroundAndBorders:finalRect
                                                backgroundColor:backgroundColor
                                                    borderColor:borderColor
                                                        isFirst:isFirst
                                                         isLast:isLast];
                                 CGContextRestoreGState(context);
                               }];
}

#pragma mark - Drawing Logic

- (void)drawBackgroundAndBorders:(CGRect)rect
                 backgroundColor:(RCTUIColor *)backgroundColor
                     borderColor:(RCTUIColor *)borderColor
                         isFirst:(BOOL)isFirst
                          isLast:(BOOL)isLast
{
  UIBezierPath *path = [self pathForRect:rect isFirst:isFirst isLast:isLast];
  [backgroundColor setFill];
  [path fill];

  if (borderColor) {
    [borderColor setStroke];
    UIBezierPath *strokePath =
        (isFirst && isLast) ? path : [self openBorderPathForRect:rect isFirst:isFirst isLast:isLast];
    strokePath.lineWidth = kCodeBackgroundBorderWidth;
    BezierPathSetRoundStyle(strokePath);
    [strokePath stroke];
  }
}

- (UIBezierPath *)pathForRect:(CGRect)rect isFirst:(BOOL)isFirst isLast:(BOOL)isLast
{
#if !TARGET_OS_OSX
  UIRectCorner corners = 0;
  if (isFirst)
    corners |= (UIRectCornerTopLeft | UIRectCornerBottomLeft);
  if (isLast)
    corners |= (UIRectCornerTopRight | UIRectCornerBottomRight);

  return [UIBezierPath bezierPathWithRoundedRect:rect
                               byRoundingCorners:corners
                                     cornerRadii:CGSizeMake(_config.codeBorderRadius, _config.codeBorderRadius)];
#else
  // NSBezierPath doesn't support per-corner rounding — use uniform corner radius
  CGFloat cornerRadius = (isFirst || isLast) ? _config.codeBorderRadius : 0;
  return UIBezierPathWithRoundedRect(rect, cornerRadius);
#endif
}

- (UIBezierPath *)openBorderPathForRect:(CGRect)rect isFirst:(BOOL)isFirst isLast:(BOOL)isLast
{
  UIBezierPath *path = [UIBezierPath bezierPath];
  CGFloat r = _config.codeBorderRadius;
  CGFloat inset = kCodeBackgroundBorderWidth / 2.0;
  CGRect insetRect = CGRectInset(rect, inset, inset);

  if (isFirst) {
    [path moveToPoint:CGPointMake(CGRectGetMaxX(rect), insetRect.origin.y)];
    BezierPathAddLine(path, CGPointMake(insetRect.origin.x + r, insetRect.origin.y));
    BezierPathAddQuadCurve(path, CGPointMake(insetRect.origin.x, insetRect.origin.y + r),
                           CGPointMake(insetRect.origin.x, insetRect.origin.y));
    BezierPathAddLine(path, CGPointMake(insetRect.origin.x, CGRectGetMaxY(insetRect) - r));
    BezierPathAddQuadCurve(path, CGPointMake(insetRect.origin.x + r, CGRectGetMaxY(insetRect)),
                           CGPointMake(insetRect.origin.x, CGRectGetMaxY(insetRect)));
    BezierPathAddLine(path, CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(insetRect)));
  } else if (isLast) {
    [path moveToPoint:CGPointMake(rect.origin.x, insetRect.origin.y)];
    BezierPathAddLine(path, CGPointMake(CGRectGetMaxX(insetRect) - r, insetRect.origin.y));
    BezierPathAddQuadCurve(path, CGPointMake(CGRectGetMaxX(insetRect), insetRect.origin.y + r),
                           CGPointMake(CGRectGetMaxX(insetRect), insetRect.origin.y));
    BezierPathAddLine(path, CGPointMake(CGRectGetMaxX(insetRect), CGRectGetMaxY(insetRect) - r));
    BezierPathAddQuadCurve(path, CGPointMake(CGRectGetMaxX(insetRect) - r, CGRectGetMaxY(insetRect)),
                           CGPointMake(CGRectGetMaxX(insetRect), CGRectGetMaxY(insetRect)));
    BezierPathAddLine(path, CGPointMake(rect.origin.x, CGRectGetMaxY(insetRect)));
  } else {
    [path moveToPoint:CGPointMake(rect.origin.x, insetRect.origin.y)];
    BezierPathAddLine(path, CGPointMake(CGRectGetMaxX(rect), insetRect.origin.y));
    [path moveToPoint:CGPointMake(rect.origin.x, CGRectGetMaxY(insetRect))];
    BezierPathAddLine(path, CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(insetRect)));
  }
  return path;
}

#pragma mark - Helpers

- (CGFloat)findReferenceHeightForRange:(NSRange)range textStorage:(NSTextStorage *)textStorage
{
  if (range.location == NSNotFound || range.length == 0 || !textStorage) {
    return [_config paragraphFontSize] * 1.2;
  }
  NSNumber *lineHeightValue = [textStorage attribute:@"BlockLineHeight" atIndex:range.location effectiveRange:NULL];
  return lineHeightValue ? [lineHeightValue doubleValue] : ([_config paragraphFontSize] * 1.2);
}

@end