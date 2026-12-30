#pragma once
#ifdef _WIN32
#include <stdio.h>
#include <string.h>
#define MIN(a,b) ((a)<(b)?(a):(b))
#define MAX(a,b) ((a)>(b)?(a):(b))
#define strlcpy(dst,src,cap) snprintf((dst),(cap),"%s",(src))
#endif
