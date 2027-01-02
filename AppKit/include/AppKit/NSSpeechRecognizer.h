/*
 This file is part of Darling.

 Copyright (C) 2027 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <Foundation/NSObject.h>
#import <AppKit/AppKitIvarLayout.h>

@class NSArray, NSString;
@protocol NSSpeechRecognizerDelegate;

#define _NS_SIDE_NSSpeechRecognizer 0, 1,
@interface NSSpeechRecognizer : NSObject {
    NS_EXTRA_IVARS_BEGIN(NSSpeechRecognizer)
        NSArray *_commands;
        NSString *_title;
        id _delegate; // weak
        BOOL _blocksOtherRecognizers;
        BOOL _listensInForegroundOnly;
    NS_SIDE_IVARS_END(NSSpeechRecognizer)
}
@property (copy, nullable) NSArray<NSString *> *commands;
@property (weak, nullable) id<NSSpeechRecognizerDelegate> delegate;
@property (copy, nullable) NSString *displayedCommandsTitle;
@property BOOL blocksOtherRecognizers;
@property BOOL listensInForegroundOnly;
- (void) startListening;
- (void) stopListening;
@end

@protocol NSSpeechRecognizerDelegate <NSObject>
@optional
- (void) speechRecognizer: (NSSpeechRecognizer *) sender didRecognizeCommand: (NSString *) command;
@end
