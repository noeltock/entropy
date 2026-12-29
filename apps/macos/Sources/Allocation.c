// Read file metadata only. Fail closed on partial data, remote mounts or a changed target.
#include <sys/attr.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/mount.h>
#include <fts.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <errno.h>
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <limits.h>
typedef struct __attribute__((packed,aligned(4))) {
    uint32_t length;
    attribute_set_t returned;
    off_t priv;
} private_record;

static int64_t add_private(FTSENT *e, int64_t bytes) {
    struct attrlist request={0};
    request.bitmapcount=ATTR_BIT_MAP_COUNT;
    request.commonattr=ATTR_CMN_RETURNED_ATTRS;
    request.forkattr=ATTR_CMNEXT_PRIVATESIZE;
    private_record rec={0};
    if (getattrlist(e->fts_path,&request,&rec,sizeof(rec),FSOPT_NOFOLLOW|FSOPT_ATTR_CMN_EXTENDED|FSOPT_PACK_INVAL_ATTRS) ||
        !(rec.returned.forkattr&ATTR_CMNEXT_PRIVATESIZE) || rec.priv<0 || rec.priv>e->fts_statp->st_blocks*512) return -1;
    return rec.priv > INT64_MAX - bytes ? -1 : bytes + rec.priv;
}

int64_t private_bytes(const char *root, uint64_t deadline) {
    struct stat first, last, marker;
    struct statfs vol;
    char git[PATH_MAX], resolved[PATH_MAX];
    if (!realpath(root,resolved) || strcmp(root,resolved) || lstat(root,&first) ||
        !S_ISDIR(first.st_mode) || statfs(root,&vol) || !(vol.f_flags & MNT_LOCAL) ||
        strcmp(vol.f_fstypename,"apfs")) return -1;
    if (snprintf(git,sizeof(git),"%s/.git",root)>=sizeof(git) ||
        lstat(git,&marker) || !S_ISREG(marker.st_mode)) return -1;
    char *paths[]={resolved,NULL};
    FTS *walk=fts_open(paths,FTS_NOCHDIR|FTS_PHYSICAL|FTS_XDEV,NULL);
    if (!walk) return -1;
    int64_t bytes=0;
    for (;;) {
        if (clock_gettime_nsec_np(CLOCK_UPTIME_RAW)>deadline) { bytes=-1;break; }
        errno=0;
        FTSENT *e=fts_read(walk);
        if (!e) { if(errno) bytes=-1; break; }
        if (e->fts_info==FTS_ERR || e->fts_info==FTS_DNR || e->fts_info==FTS_NS ||
            e->fts_info==FTS_DC || (e->fts_info==FTS_D && e->fts_statp->st_dev!=first.st_dev)) {bytes=-1;break;}
        if (e->fts_info!=FTS_F || e->fts_statp->st_nlink>1 || !e->fts_statp->st_blocks) continue;
        bytes=add_private(e,bytes);
        if(bytes<0) break;
    }
    fts_close(walk);
    if (lstat(root,&last) || first.st_ino!=last.st_ino || first.st_dev!=last.st_dev ||
        first.st_mtimespec.tv_sec!=last.st_mtimespec.tv_sec || first.st_mtimespec.tv_nsec!=last.st_mtimespec.tv_nsec) return -1;
    return bytes;
}

// Walk only the approved cache. Refuse aliases, foreign data, repositories,
// unsupported files, mounted children and changes since the saved observation.
int cache_tree_safe(const char *root, int64_t scanned, uint64_t deadline, int64_t *privateSize) {
    struct stat first, last, parent;
    struct statfs vol;
    char resolved[PATH_MAX], up[PATH_MAX];
    if (!realpath(root,resolved) || strcmp(root,resolved) || lstat(root,&first) ||
        !S_ISDIR(first.st_mode) || statfs(root,&vol) || !(vol.f_flags & MNT_LOCAL) ||
        snprintf(up,sizeof(up),"%s/..",root)>=sizeof(up) || stat(up,&parent) ||
        parent.st_dev!=first.st_dev || parent.st_uid!=getuid()) return 0;
    char *paths[]={resolved,NULL};
    FTS *walk=fts_open(paths,FTS_NOCHDIR|FTS_PHYSICAL|FTS_XDEV,NULL);
    if (!walk) return 0;
    // An unavailable allocation estimate never relaxes the safety walk.
    *privateSize = strcmp(vol.f_fstypename,"apfs") ? -1 : 0;
    int ok=0;
    while (clock_gettime_nsec_np(CLOCK_UPTIME_RAW)<deadline) {
        errno=0;
        FTSENT *e=fts_read(walk);
        if (!e) {ok=!errno;break;}
        if (e->fts_info!=FTS_D && e->fts_info!=FTS_DP && e->fts_info!=FTS_F) break;
        struct stat *st=e->fts_statp;
        if (st->st_dev!=first.st_dev || st->st_uid!=getuid() || st->st_ctime>=scanned ||
            st->st_mtime>=scanned || !strcasecmp(e->fts_name,".git") ||
            (e->fts_info==FTS_F && st->st_nlink!=1)) break;
        if (*privateSize>=0 && e->fts_info==FTS_F && st->st_blocks)
            *privateSize=add_private(e,*privateSize);
    }
    if (fts_close(walk) || lstat(root,&last) || first.st_ino!=last.st_ino ||
        first.st_dev!=last.st_dev || first.st_ctimespec.tv_sec!=last.st_ctimespec.tv_sec ||
        first.st_ctimespec.tv_nsec!=last.st_ctimespec.tv_nsec) return 0;
    return ok;
}
