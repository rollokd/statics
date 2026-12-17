#include <libproc.h>
#include <sys/resource.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
int main(int c,char**v){int s=atoi(v[1]);struct rusage_info_v6 a[20],b[20];int ok[20];
mach_timebase_info_data_t t;mach_timebase_info(&t);double k=(double)t.numer/t.denom/1e9;
for(int i=2;i<c;i++)ok[i]=proc_pid_rusage(atoi(v[i]),6,(rusage_info_t*)&a[i]);
sleep(s);
for(int i=2;i<c;i++){if(ok[i]||proc_pid_rusage(atoi(v[i]),6,(rusage_info_t*)&b[i])){printf("%s denied\n",v[i]);continue;}
char n[256]="";proc_name(atoi(v[i]),n,256);
printf("%-28s cpu %.3f%% of a core  energy %.2f mW  idlewk/s %.2f intwk/s %.2f  footprint %.0f MB\n",n,100*k*((b[i].ri_user_time+b[i].ri_system_time)-(a[i].ri_user_time+a[i].ri_system_time))/s,(b[i].ri_energy_nj-a[i].ri_energy_nj)/1e6/s,(double)(b[i].ri_pkg_idle_wkups-a[i].ri_pkg_idle_wkups)/s,(double)(b[i].ri_interrupt_wkups-a[i].ri_interrupt_wkups)/s,b[i].ri_phys_footprint/1048576.0);}}
