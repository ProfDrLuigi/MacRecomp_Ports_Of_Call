#pragma once
#import <Foundation/Foundation.h>

BOOL POCGameInstalled(NSURL *directory);
BOOL POCImportGame(NSURL *source, NSURL *directory, NSError **error);
