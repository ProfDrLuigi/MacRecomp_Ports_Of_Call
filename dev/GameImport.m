#import "GameImport.h"
#import <CommonCrypto/CommonDigest.h>
#import <libkern/OSByteOrder.h>
#include <strings.h>
#include <zlib.h>

// Generated from the same manifest as the developer build. All offsets are
// resolved only after verifying the original executable.
typedef struct {
    const char *path, *digest;
} RequiredFile;
typedef struct {
    const char *digest;
    unsigned size;
    const char *encoded;
} ImportDelta;
#include "build/gamefiles.inc"

static NSString *digest(NSData *data) {
    if (!data || data.length > UINT32_MAX) return nil;
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, hash);
    NSMutableString *hex = [NSMutableString stringWithCapacity:64];
    for (unsigned i = 0; i < sizeof(hash); i++) [hex appendFormat:@"%02x", hash[i]];
    return hex;
}

static uint32_t wordAt(const uint8_t *p, unsigned offset) {
    return OSReadBigInt32(p, offset * 4);
}

enum { Sectors = 1760, SectorSize = 512 };
typedef struct {
    const uint8_t *bytes;
    bool seen[Sectors];
} Disk;

static const uint8_t *sector(Disk *disk, uint32_t n) {
    if (n < 2 || n >= Sectors || disk->seen[n]) return NULL;
    disk->seen[n] = true;
    const uint8_t *p = disk->bytes + n * SectorSize;
    uint32_t sum = 0;
    for (unsigned i = 0; i < 128; i++) sum += wordAt(p, i);
    return sum == 0 ? p : NULL;
}

static NSData *fileContents(Disk *disk, uint32_t index, const uint8_t *header) {
    NSMutableData *file = [NSMutableData data];
    for (uint32_t n = wordAt(header, 4); n; ) {
        const uint8_t *p = sector(disk, n);
        if (!p || wordAt(p, 0) != 8 || wordAt(p, 1) != index || wordAt(p, 3) > 488) return nil;
        [file appendBytes:p + 24 length:wordAt(p, 3)];
        n = wordAt(p, 4);
    }
    return file.length == wordAt(header, 81) ? file : nil;
}

static NSString *canonicalKey(NSString *name) {
    for (NSString *alias in programAliases()) {
        if ([name isEqual:alias.lowercaseString]) return @"portsofcall";
        if ([name isEqual:[alias.lowercaseString stringByAppendingString:@".info"]]) return @"portsofcall.info";
    }
    return name;
}

static BOOL readDirectory(Disk *disk, const uint8_t *dir, NSString *prefix,
                          NSMutableDictionary<NSString *, NSData *> *files) {
    for (unsigned bucket = 6; bucket < 78; bucket++) {
        for (uint32_t n = wordAt(dir, bucket); n; ) {
            const uint8_t *p = sector(disk, n);
            if (!p || !p[432] || p[432] > 30) return NO;
            NSString *name = [[NSString alloc] initWithBytes:p + 433 length:p[432]
                                                    encoding:NSISOLatin1StringEncoding];
            if (!name || [name containsString:@"/"]) return NO;
            NSString *key = [prefix stringByAppendingString:name.lowercaseString];
            if (wordAt(p, 127) == 2 && ([key isEqual:@"fonts"] || [key isEqual:@"fonts/rdk1"])) {
                if (!readDirectory(disk, p, [key stringByAppendingString:@"/"], files)) return NO;
            } else if (wordAt(p, 127) == UINT32_MAX - 2) {
                if (!prefix.length) key = canonicalKey(key);
                for (unsigned i = 0; i < RequiredCount; i++) {
                    if (![key isEqual:[NSString stringWithUTF8String:required[i].path].lowercaseString]) continue;
                    if (files[key]) return NO;
                    files[key] = fileContents(disk, n, p);
                    if (!files[key]) return NO;
                }
            }
            n = wordAt(p, 124);
        }
    }
    return YES;
}

static NSDictionary *readDisk(NSData *image) {
    if (image.length != Sectors * SectorSize || memcmp(image.bytes, "DOS\0", 4)) return nil;
    Disk disk = { .bytes = image.bytes };
    const uint8_t *root = sector(&disk, 880);
    NSMutableDictionary *files = [NSMutableDictionary dictionary];
    return root && readDirectory(&disk, root, @"", files) ? files : nil;
}

// The verified Amiga program contains two initialized hunks and a BSS hunk.
// The runtime's data segment starts 0x30000 bytes after the code segment.
static NSData *relocate(NSData *program) {
    const uint8_t *input = program.bytes;
    NSUInteger offset = 0;
    const uint32_t bases[] = {0x10000, 0x40000, 0x50000};
    NSMutableData *output = [NSMutableData dataWithLength:240992];
    uint8_t *buffer = output.mutableBytes;
    if (program.length < 32 || wordAt(input, 0) != 1011 || wordAt(input, 2) != 3) return nil;
    offset = 32;
    for (unsigned index = 0; index < 3; index++) {
        if (offset + 8 > program.length) return nil;
        uint32_t type = wordAt(input + offset, 0);
        uint32_t length = wordAt(input + offset, 1) * 4;
        offset += 8;
        if (index == 2) {
            if (type != 1003 || offset + 4 != program.length || wordAt(input + offset, 0) != 1010) return nil;
            break;
        }
        NSUInteger start = bases[index] - bases[0];
        if (type != 1001 + index || length > output.length - start || length > program.length - offset) return nil;
        uint8_t *section = buffer + start;
        memcpy(section, input + offset, length);
        offset += length;
        while (offset + 4 <= program.length) {
            uint32_t tag = wordAt(input + offset, 0);
            offset += 4;
            if (tag == 1010) break;
            if (tag != 1004) return nil;
            for (;;) {
                if (offset + 4 > program.length) return nil;
                uint32_t count = wordAt(input + offset, 0);
                offset += 4;
                if (!count) break;
                if (offset + 4 > program.length) return nil;
                uint32_t target = wordAt(input + offset, 0);
                offset += 4;
                if (target >= 3 || count > (program.length - offset) / 4) return nil;
                for (uint32_t i = 0; i < count; i++) {
                    uint32_t at = wordAt(input + offset, 0);
                    offset += 4;
                    if (at > length || length - at < 4) return nil;
                    OSWriteBigInt32(section, at, OSReadBigInt32(section, at) + bases[target]);
                }
            }
        }
    }
    return [digest(output) isEqual:memoryDigest] ? output : nil;
}

static BOOL matches(NSData *data, const char *hash) {
    return [digest(data) isEqual:[NSString stringWithUTF8String:hash]];
}

// Only called for a matching, complete set of source file hashes. The table
// comes from the signed app. No offsets or deltas are read from the archive.
static NSData *convertFile(NSData *source, const ImportDelta *change) {
    if (!source || source.length > Sectors * SectorSize ||
        !change->size || change->size > 2 * Sectors * SectorSize) return nil;
    NSString *encoded = [NSString stringWithUTF8String:change->encoded];
    NSData *packed = [[NSData alloc] initWithBase64EncodedString:encoded options:0];
    NSMutableData *delta = [NSMutableData dataWithLength:change->size];
    uLongf size = change->size;
    if (!packed || uncompress(delta.mutableBytes, &size, packed.bytes, packed.length) != Z_OK ||
        size != change->size) return nil;

    NSMutableData *result = [NSMutableData dataWithLength:source.length];
    const uint8_t *input = source.bytes, *p = delta.bytes;
    uint8_t *output = result.mutableBytes;
    NSUInteger pos = 0, written = 0;
    while (pos < size) {
        if (size - pos < 8) return nil;
        uint32_t at = wordAt(p + pos, 0), count = wordAt(p + pos, 1);
        pos += 8;
        if (!count || at > source.length || count > source.length - at ||
            count > size - pos || count > result.length - written) return nil;
        for (NSUInteger j = 0; j < count; j++) output[written + j] = input[at + j] + p[pos + j];
        written += count;
        pos += count;
    }
    result.length = written;
    return result;
}

static NSDictionary *normalizedFiles(NSDictionary *files) {
    if (files.count != RequiredCount) return nil;
    NSString *names[RequiredCount], *hashes[RequiredCount];
    for (unsigned i = 0; i < RequiredCount; i++) {
        names[i] = [NSString stringWithUTF8String:required[i].path].lowercaseString;
        hashes[i] = digest(files[names[i]]);
        if (!hashes[i]) return nil;
    }
    for (unsigned e = 0; e < sizeof(editions) / sizeof(*editions); e++) {
        // Reject mixed editions, even if each individual file is recognized.
        unsigned i = 0;
        for (; i < RequiredCount; i++) {
            const ImportDelta *change = editions[e][i];
            const char *expected = change ? change->digest : required[i].digest;
            if (![hashes[i] isEqual:[NSString stringWithUTF8String:expected]]) break;
        }
        if (i != RequiredCount) continue;
        if (e == 0) return files;
        NSMutableDictionary *result = [files mutableCopy];
        for (i = 0; i < RequiredCount; i++) {
            const ImportDelta *change = editions[e][i];
            if (!change) continue;
            NSData *converted = convertFile(files[names[i]], change);
            if (!matches(converted, required[i].digest)) return nil;
            result[names[i]] = converted;
        }
        return result;
    }
    return nil;
}

static NSDictionary *readFolder(NSURL *source) {
    NSMutableDictionary *files = [NSMutableDictionary dictionary];
    for (unsigned i = 0; i < RequiredCount; i++) {
        NSString *path = [NSString stringWithUTF8String:required[i].path];
        NSData *bytes = [NSData dataWithContentsOfURL:[source URLByAppendingPathComponent:path]];
        if (bytes) files[path.lowercaseString] = bytes;
    }
    if (files[@"portsofcall"] || files[@"portsofcall.info"]) return normalizedFiles(files);
    for (NSString *alias in programAliases()) {
        NSURL *program = [source URLByAppendingPathComponent:alias];
        files[@"portsofcall"] = [NSData dataWithContentsOfURL:program];
        files[@"portsofcall.info"] = [NSData dataWithContentsOfURL:[program URLByAppendingPathExtension:@"info"]];
        NSDictionary *candidate = normalizedFiles(files);
        if (candidate) return candidate;
    }
    return nil;
}

// Read ADF entries directly from the ZIP central directory. Entry names
// are used only for selection, never as filesystem paths.
static uint32_t little32(const uint8_t *p, unsigned offset) {
    return OSReadLittleInt32(p, offset);
}

static uint16_t little16(const uint8_t *p, unsigned offset) {
    return OSReadLittleInt16(p, offset);
}

static NSData *unpackEntry(const uint8_t *bytes, NSUInteger limit, const uint8_t *entry) {
    NSUInteger start = little32(entry, 42);
    NSUInteger packed = little32(entry, 20);
    uint16_t method = little16(entry, 10);
    if (start + 30 > limit || (little16(entry, 8) & 1) || (method != 0 && method != 8)) return nil;
    const uint8_t *local = bytes + start;
    if (little32(local, 0) != 0x04034b50 || little16(local, 8) != method) return nil;
    start += 30 + little16(local, 26) + little16(local, 28);
    if (start > limit || packed > limit - start) return nil;
    const uint8_t *data = bytes + start;
    const unsigned size = Sectors * SectorSize;
    NSData *image;
    if (method == 0) {
        if (packed != size) return nil;
        image = [NSData dataWithBytes:data length:size];
    } else {
        NSMutableData *out = [NSMutableData dataWithLength:size];
        z_stream stream = {0};
        stream.next_in = (Bytef *)data;
        stream.avail_in = (uInt)packed;
        stream.next_out = out.mutableBytes;
        stream.avail_out = size;
        if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) return nil;
        int result = inflate(&stream, Z_FINISH);
        inflateEnd(&stream);
        if (result != Z_STREAM_END || stream.total_out != size || stream.total_in != packed) return nil;
        image = out;
    }
    return crc32(0, image.bytes, size) == little32(entry, 16) ? image : nil;
}

static NSDictionary *readZip(NSData *zip) {
    const uint8_t *bytes = zip.bytes;
    if (zip.length < 22) return nil;
    NSUInteger end = zip.length - 22;
    NSUInteger first = end > UINT16_MAX ? end - UINT16_MAX : 0;
    for (;;) {
        if (little32(bytes + end, 0) == 0x06054b50 && end + 22 + little16(bytes + end, 20) == zip.length) break;
        if (end == first) return nil;
        end--;
    }
    const uint8_t *footer = bytes + end;
    if (little16(footer, 4) || little16(footer, 6)) return nil;
    NSUInteger start = little32(footer, 16);
    NSUInteger length = little32(footer, 12);
    if (start > end || length > end - start) return nil;
    NSUInteger pos = start;
    for (unsigned i = 0; i < little16(footer, 10); i++) {
        if (pos + 46 > start + length) return nil;
        const uint8_t *entry = bytes + pos;
        if (little32(entry, 0) != 0x02014b50) return nil;
        unsigned nameLength = little16(entry, 28);
        pos += 46 + nameLength + little16(entry, 30) + little16(entry, 32);
        if (pos > start + length) return nil;
        if (nameLength < 4 || little32(entry, 24) != Sectors * SectorSize ||
            strncasecmp((const char *)entry + 46 + nameLength - 4, ".adf", 4)) continue;
        @autoreleasepool {
            NSDictionary *candidate = normalizedFiles(readDisk(unpackEntry(bytes, start, entry)));
            if (candidate) return candidate;
        }
    }
    return nil;
}

static NSDictionary *readImage(NSURL *url) {
    NSData *data = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:nil];
    if (data.length >= 4 && little32(data.bytes, 0) == 0x04034b50) return readZip(data);
    return normalizedFiles(readDisk(data));
}

static NSDictionary<NSString *, NSData *> *installedFiles(NSURL *directory) {
    NSMutableDictionary *files = [NSMutableDictionary dictionary];
    for (unsigned i = 0; i < RequiredCount; i++) {
        NSString *name = i ? [NSString stringWithUTF8String:required[i].path].lastPathComponent : @"memory.bin";
        NSData *bytes = [NSData dataWithContentsOfURL:[directory URLByAppendingPathComponent:name]];
        if (i ? !matches(bytes, required[i].digest) : ![digest(bytes) isEqual:memoryDigest]) return nil;
        files[name] = bytes;
    }
    return files;
}

// The destination also contains Games/ and may contain unrelated files.
// Write only verified files, one atomic replacement at a time. An interrupted
// install fails the full manifest check and can be retried on the next launch.
static BOOL storeGameFiles(NSDictionary<NSString *, NSData *> *files, NSURL *directory, NSError **error) {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    for (NSString *name in files) {
        NSURL *target = [directory URLByAppendingPathComponent:name];
        if (![files[name] writeToURL:target options:NSDataWritingAtomic error:error]) return NO;
    }
    return YES;
}

BOOL POCPrepareGame(NSURL *directory, NSError **error) {
    if (installedFiles(directory)) return YES;
    NSURL *legacy = [directory URLByAppendingPathComponent:@"Amiga-1.1" isDirectory:YES];
    NSDictionary *files = installedFiles(legacy);
    return files && storeGameFiles(files, directory, error);
}

BOOL POCImportGame(NSURL *source, NSURL *directory, NSError **error) {
    NSNumber *isDirectory;
    if (![source getResourceValue:&isDirectory forKey:NSURLIsDirectoryKey error:error]) return NO;
    NSDictionary *disk = isDirectory.boolValue ? readFolder(source) : readImage(source);
    if (!disk) return NO;
    NSMutableDictionary<NSString *, NSData *> *files = [NSMutableDictionary dictionary];
    for (unsigned i = 0; i < RequiredCount; i++) {
        NSString *path = [NSString stringWithUTF8String:required[i].path];
        NSData *bytes = disk[path.lowercaseString];
        if (i == 0) {
            files[@"memory.bin"] = relocate(bytes);
            if (!files[@"memory.bin"]) return NO;
        } else {
            files[path.lastPathComponent] = bytes;
        }
    }

    return storeGameFiles(files, directory, error);
}
