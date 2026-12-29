#pragma once
#import <Foundation/Foundation.h>

// Uses a verified install or copies an earlier Amiga-1.1 install into the app folder.
BOOL POCPrepareGame(NSURL *directory, NSError **error);
BOOL POCImportGame(NSURL *source, NSURL *directory, NSError **error);
