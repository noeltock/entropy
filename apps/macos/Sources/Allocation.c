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

int64_t private_bytes(const char *root, uint64_t deadline) {
    struct stat first, last, marker;
    struct statfs vol;
    char git[PATH_MAX], resolved[PATH_MAX];
    if (!realpath(root,resolved) || strcmp(root,resolved) || lstat(root,&first) ||
        !S_ISDIR(first.st_mode) || statfs(root,&vol) || !(vol.f_flags & MNT_LOCAL) ||
        strcmp(vol.f_fstypename,"apfs")) return -1;
    if (snprintf(git,sizeof(git),"%s/.git",root)>=sizeof(git) ||
        lstat(git,&marker) || !S_ISREG(marker.st_mode)) return -1;
    struct attrlist request={0};
    request.bitmapcount=ATTR_BIT_MAP_COUNT;
    request.commonattr=ATTR_CMN_RETURNED_ATTRS;
    request.forkattr=ATTR_CMNEXT_PRIVATESIZE;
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
        private_record rec={0};
        if (getattrlist(e->fts_path,&request,&rec,sizeof(rec),FSOPT_NOFOLLOW|FSOPT_ATTR_CMN_EXTENDED|FSOPT_PACK_INVAL_ATTRS) ||
            !(rec.returned.forkattr&ATTR_CMNEXT_PRIVATESIZE) || rec.priv<0 || rec.priv>e->fts_statp->st_blocks*512) {bytes=-1;break;}
        bytes+=rec.priv;
    }
    fts_close(walk);
    if (lstat(root,&last) || first.st_ino!=last.st_ino || first.st_dev!=last.st_dev ||
        first.st_mtimespec.tv_sec!=last.st_mtimespec.tv_sec || first.st_mtimespec.tv_nsec!=last.st_mtimespec.tv_nsec) return -1;
    return bytes;
}
