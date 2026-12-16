// Reads the internal drive's own estimate of how much of its life is used, in percent.
// Returns -1 when there is no data. Written in C because the interface isn't available from Swift.
int StaticsDriveLifeUsed(void);
