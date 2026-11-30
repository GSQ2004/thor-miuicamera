/* Link with --wrap=ioctl,--wrap=syscall. All kernel requests are simulated. */
#include <stdarg.h>
#define main guard_main
#include "../../native/ksu_mount_guard.c"
#undef main
#include <assert.h>
static struct profile mock_profile;
static int writes, denied, readback_failure, gets, api;
uid_t __wrap_getuid(void) { return 0; }
static uint8_t hidden(void) { return mock_profile.config[0] ? 1 : mock_profile.config[1]; }
long __wrap_syscall(long nr, ...) {
    assert(nr == __NR_reboot);
    va_list ap; va_start(ap,nr);
    (void)va_arg(ap,int); (void)va_arg(ap,int); (void)va_arg(ap,int);
    *va_arg(ap,int*)=123; va_end(ap); return 0;
}
int __wrap_ioctl(int handle, unsigned long request, ...) {
    (void)handle;
    va_list ap; va_start(ap,request); void *out=va_arg(ap,void*); va_end(ap);
    switch (_IOC_NR(request)) {
    case 2: *(struct info*)out=(struct info){.version=12345,.uapi=api}; return 0;
    case 8: ((struct uid_flag*)out)->value=mock_profile.allow_su; return 0;
    case 9: ((struct uid_flag*)out)->value=hidden(); return 0;
    case 11:
        if (denied) {errno=EPERM; return -1;}
        *(struct profile*)out=mock_profile;
        if (readback_failure && ++gets==2) ((struct profile*)out)->config[1]=1;
        return 0;
    case 12: writes++; mock_profile=*(struct profile*)out; return 0;
    default: errno=ENOTTY; return -1;
    }
}
static void reset(void) {
    memset(&mock_profile,0,sizeof(mock_profile));
    mock_profile.version=4; mock_profile.uid=12345;
    strcpy(mock_profile.key,"com.android.camera");
    mock_profile.config[0]=1; mock_profile.config[1]=1;
    mock_profile.config[47]=93; /* preserve unrelated bytes */
    writes=denied=readback_failure=gets=0; api=6; fd=-1;
}
int main(int argc,char **argv) {
    assert(argc==2);
    char directory[1024]; snprintf(directory,sizeof(directory),"%s/guard.XXXXXX",argv[1]);
    assert(mkdtemp(directory));
    char *args[]={"guard","ensure","com.android.camera","12345",directory};
    reset(); denied=1; assert(guard_main(5,args)!=0 && writes==0);
    reset(); denied=1; mock_profile.config[0]=mock_profile.config[1]=0;
    assert(guard_main(5,args)==0 && writes==0);
    reset(); api=7; assert(guard_main(5,args)!=0 && writes==0);
    reset(); mock_profile.version=3; assert(guard_main(5,args)!=0 && writes==0);
    reset(); mock_profile.allow_su=1; assert(guard_main(5,args)!=0 && writes==0);
    reset(); struct profile original=mock_profile;
    readback_failure=1;
    assert(guard_main(5,args)!=0 && writes==2 && memcmp(&original,&mock_profile,sizeof(original))==0);
    char backup[1200];snprintf(backup,sizeof(backup),"%s/com.android.camera-12345.profile",directory);assert(unlink(backup)==0);
    reset(); assert(guard_main(5,args)==0 && writes==1);
    assert(!mock_profile.allow_su && !mock_profile.config[0] && !mock_profile.config[1] && mock_profile.config[47]==93);
    char *restore[]={"guard","restore","com.android.camera","12345",backup};
    assert(guard_main(5,restore)==0 && writes==2 && memcmp(&original,&mock_profile,sizeof(original))==0);
    puts("PASS: denied/future/version/root refusals; targeted update; readback rollback; unrelated bytes preserved");
    return 0;
}
