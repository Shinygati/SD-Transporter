#include "../../shared/walkerclassic.h"
#include "../../shared/walker_shell.h"
#include "../../shared/console_audio.h"
#include "../../shared/companion_language.h"
/* Pokéwalker companion: graphical UI, walker discovery and open-session
 * walking (including sleep). GPL-3.0-or-later. */
#include "lease.h"
#include "sdrename.h"
#include "syncnet.h"
#include "ui.h"
#include "walkerfile.h"
#include "species.h"
#include "backups.h"
#include "hgss_courses.h"
#ifdef __NDS__
#include "wifi_setup.h"
#endif
#include <3ds.h>
#include <dirent.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#ifdef __NDS__
#define CONFIG_DIR "/data/pokewalker"
#define ROMS_ROOT "/roms"
#define STORAGE_ROOT "/"
#else
#define CONFIG_DIR "sdmc:/3ds/pokewalker3ds"
#define ROMS_ROOT "sdmc:/roms"
#define STORAGE_ROOT "sdmc:/"
#endif
#define CONFIG_PATH CONFIG_DIR "/config.ini"
#define MAX_WALKERS 128
#define MAX_DIRS 1024
static UIState ui;
static char phoneTargets[MAX_WALKERS][512];
static char recoveryPaths[MAX_WALKERS][512], backupTarget[512];
static int recoveryCount;
static char paths[MAX_WALKERS][512], folders[MAX_DIRS][512];
static char scanRoot[512] = ROMS_ROOT, folderPath[512];
static int pickerReturn, customScan;
static uint8_t statuses[MAX_WALKERS], ee[WALKER_FILE_SIZE],
    scratch[WALKER_FILE_SIZE];
static int folderCount, folderIndex, validateIndex, scanPhase, opened = -1,
                                                               dirty, quit, exitRequested, configDirty;
static DIR *directory;
static uint32_t diskCrc, lastAdvance, nativeFsError, sensorBaseline;
static int sensorBaselineValid;
static int32_t classic[WALKER_CLASSIC_STATE];
static uint8_t classicPixels[WALKER_CLASSIC_PIXELS], nextClassicPixels[WALKER_CLASSIC_PIXELS];
static uint64_t deadline;
static int resultReturn = UI_HOME;

static uint32_t now(void) {
  time_t t = time(NULL);
  return t > WALKER_EPOCH_UNIX ? (uint32_t)(t - WALKER_EPOCH_UNIX) : 0;
}
static int readPedometer(uint32_t *value) {
#ifndef __NDS__
  return ui.sensorAvailable && R_SUCCEEDED(PTMU_GetTotalStepCount(value));
#else
  (void)value;
  return 0;
#endif
}
static void rebaseSensor(void) {
  sensorBaselineValid = readPedometer(&sensorBaseline);
}
static void sampleSensor(void) {
  uint32_t measured;
  if (!ui.sensorEnabled || !readPedometer(&measured))
    return;
  if (sensorBaselineValid && measured >= sensorBaseline) {
    WalkerReport report;
    walkerAddSteps(ee, now(), measured - sensorBaseline, &report);
    if (report.steps || report.events)
      dirty = 1;
  }
  sensorBaseline = measured;
  sensorBaselineValid = 1;
}
static void notify(const char *s) { uiNotify(&ui, s, osGetTime()); }
static void message(const char *s) {
  snprintf(ui.message, sizeof(ui.message), "%s", s);
}
static const char *nameOf(const char *p) {
  const char *s = strrchr(p, '/');
  return s ? s + 1 : p;
}
static int ends(const char *s, const char *tail) {
  size_t a = strlen(s), b = strlen(tail);
  return a >= b && !strcasecmp(s + a - b, tail);
}
static int readFile(const char *path, uint8_t *out) {
  errno = 0;
  FILE *f = fopen(path, "rb");
  if (!f)
    return 0;
  size_t n = fread(out, 1, WALKER_FILE_SIZE, f);
  int extra = fgetc(f),
      ok = !ferror(f) && n == WALKER_FILE_SIZE && extra == EOF;
  int failure = ok ? 0 : (errno ? errno : EIO);
  if (fclose(f) && !failure)
    failure = errno ? errno : EIO;
  errno = failure;
  return failure == 0;
}
static int writeFile(const char *path, const uint8_t *data) {
  errno = 0;
  FILE *f = fopen(path, "wb");
  if (!f)
    return 0;
  int failure = 0;
  if (fwrite(data, 1, WALKER_FILE_SIZE, f) != WALKER_FILE_SIZE)
    failure = errno ? errno : EIO;
  if (fflush(f) && !failure)
    failure = errno ? errno : EIO;
  /* Flush through the 3DS filesystem before reopening for verification. */
  if (!failure && fsync(fileno(f)))
    failure = errno ? errno : EIO;
  if (fclose(f) && !failure)
    failure = errno ? errno : EIO;
  errno = failure;
  return failure == 0;
}
static void ensureConfigDir(void) {
#ifdef __NDS__
  mkdir("/data", 0777);
#else
  mkdir("sdmc:/3ds", 0777);
#endif
  mkdir(CONFIG_DIR, 0777);
}
static int saveFailure(const char *stage, int code) {
  ui.saveError = 1;
  snprintf(ui.saveStage, sizeof(ui.saveStage), "%s", stage);
  snprintf(ui.saveReason, sizeof(ui.saveReason),
           uiLocal("Error %d: %s. Unsaved changes remain in memory."), code,
           strerror(code));
  if (nativeFsError)
    snprintf(ui.saveReason, sizeof(ui.saveReason),
             uiLocal("FS %08lX, error %d. Unsaved changes remain in memory."),
             (unsigned long)nativeFsError, code);
  ensureConfigDir();
  FILE *log = fopen(CONFIG_DIR "/save-error.log", "a");
  if (log) {
    fprintf(log, "%lu | %s | errno %d (%s) | %s | FS %08lX\n",
            (unsigned long)now(), stage, code, strerror(code),
            opened >= 0 ? paths[opened] : "no file",
            (unsigned long)nativeFsError);
    fclose(log);
  }
  return 0;
}
static void savingStage(const char *stage) {
  ui.saving = 1;
  snprintf(ui.saveStage, sizeof(ui.saveStage), "%s", stage);
  uiBegin(0);
  uiTop(&ui);
  uiBegin(1);
  uiBottom(&ui);
  uiEnd();
}
static int saveToDisk(void) {
  nativeFsError = 0;
  const char *p = paths[opened];
  char backup[544], temp[544], baktemp[544];
  snprintf(backup, sizeof(backup), "%s.bak", p);
  snprintf(temp, sizeof(temp), "%s.tmp", p);
  snprintf(baktemp, sizeof(baktemp), "%s.bak.tmp", p);
  if (!readFile(p, scratch))
    return saveFailure("Reading original file", errno);
  if (walkerCrc(scratch, sizeof(scratch)) != diskCrc)
    return saveFailure("File changed outside this app", EAGAIN);
  /* Companion activities may add a solo companion, never remove or replace
   * an existing strolling partner. HGSS returns and explicit deletion have
   * separate paths. Refuse a destructive in-memory image before any writes. */
  WalkerInfo previous, updated;
  if (!walkerRead(scratch, &previous) || !walkerRead(ee, &updated) ||
      (previous.registered && !updated.registered) ||
      (previous.hasPokemon &&
       (!updated.hasPokemon || updated.species != previous.species)))
    return saveFailure("Partner preservation check", EINVAL);
  /* Keep mirrored record checksums consistent and never publish a Pokemon
   * summary HGSS would turn into a malformed Pokemon. */
  walkerRepairRecords(ee);
  if (!walkerValidate(ee))
    return saveFailure("Walker data check", EINVAL);
  savingStage("Preserving the previous save...");
  if (!writeFile(baktemp, scratch))
    return saveFailure("Writing backup", errno);
  if (!readFile(baktemp, scratch))
    return saveFailure("Reading backup", errno);
  if (walkerCrc(scratch, sizeof(scratch)) != diskCrc)
    return saveFailure("Backup verification", EIO);
  if (sdRenameReplace(baktemp, backup, &nativeFsError))
    return saveFailure("Replacing backup", errno);
  savingStage("Writing updated progress...");
  if (!writeFile(temp, ee))
    return saveFailure("Writing updated walker", errno);
  if (!readFile(temp, scratch))
    return saveFailure("Reading updated walker", errno);
  if (memcmp(scratch, ee, sizeof(ee)))
    return saveFailure("Walker verification", EIO);
  savingStage("Publishing and verifying save...");
  if (sdRenameReplace(temp, p, &nativeFsError))
    return saveFailure("Replacing walker file", errno);
  if (!readFile(p, scratch) || memcmp(scratch, ee, sizeof(ee)))
    return saveFailure("Published walker verification", EIO);
  diskCrc = walkerCrc(ee, sizeof(ee));
  dirty = 0;
  ui.saveError = 0;
  return 1;
}
static int save(void) {
  if (!dirty || opened < 0 || ui.phoneLocked)
    return 1;
  if (ui.saving)
    return 0;
  savingStage("Checking the current save...");
  int ok = saveToDisk();
  ui.saving = 0;
  return ok;
}
static void refresh(void) {
  ui.loaded = walkerRead(ee, &ui.info);
  ui.ee = ee;
  ui.pendingEncounter = walkerPendingEncounter(ee);
  ui.now = now();
  ui.pending = ui.loaded && ui.walkingEnabled
                   ? walkerPendingSteps(ee, ui.now, ui.secondsPerStep)
                   : 0;
}
static int load(int index) {
  ui.loaded = 0;
  memset(&ui.info, 0, sizeof(ui.info));
  ui.pending = ui.pendingEncounter = 0;
  if (index < 0 || index >= ui.count || leaseInspect(paths[index], 0) ||
      !readFile(paths[index], ee) || !walkerRead(ee, &ui.info))
    return 0;
  diskCrc = walkerCrc(ee, sizeof(ee));
  ui.loaded = 1;
  ui.ee = ee;
  snprintf(ui.filename, sizeof(ui.filename), "%s", nameOf(paths[index]));
  return 1;
}
static int updateSteps(int show) {
  if (opened < 0 || !ui.loaded || ui.saveError)
    return 0;
  sampleSensor();
  memcpy(scratch, ee, sizeof(ee));
  WalkerReport report;
  memset(&report, 0, sizeof(report));
  if (ui.walkingEnabled)
    walkerAdvance(ee, now(), ui.secondsPerStep, &report);
  if (memcmp(scratch, ee, sizeof(ee)))
    dirty = 1;
  refresh();
  if (show || report.events) {
    if (!ui.info.hasPokemon)
      notify("No partner. Steps still count; send a Pokémon from HGSS.");
    else if (walkerPendingEncounter(ee))
      notify("A wild Pokémon is nearby! Choose the visitor tile.");
    else if (report.clockBehind)
      notify("Clock is behind the last sync; progress is preserved.");
    else if (show && !report.steps && !report.events)
      notify("Press START to save and exit.");
    else {
      char text[160];
      snprintf(text, sizeof(text),
               uiLocal("+%lu steps  ·  %u items"),
               (unsigned long)report.steps, report.items);
      notify(text);
    }
  }

  return 1;
}
static int configSave(void) {
  ensureConfigDir();
  FILE *f = fopen(CONFIG_PATH ".tmp", "w");
  if (!f)
    return 0;
  int ok = fprintf(f,
                   "; One step source at a "
                   "time.\nCONFIG_VERSION=3\nSECONDS_PER_STEP=%u\nSTEP_COUNTER="
                   "%d\nPEDOMETER=%d\nEXPANDED_ITEMS=%d\nLANGUAGE=%d\n",
                   ui.secondsPerStep, ui.walkingEnabled, ui.sensorEnabled, ui.expandedItems, ui.language) > 0;
  if (fclose(f))
    ok = 0;
  return ok &&
         sdRenameReplace(CONFIG_PATH ".tmp", CONFIG_PATH, &nativeFsError) == 0;
}
static int commitProgress(void) {
  if (configDirty) {
#ifndef __NDS__
    bool homeWasAllowed = aptIsHomeAllowed();
    aptSetHomeAllowed(false);
#endif
    savingStage("Writing settings...");
    int ok = configSave();
    int error = errno;
    ui.saving = 0;
#ifndef __NDS__
    aptSetHomeAllowed(homeWasAllowed);
#endif
    if (!ok)
      return saveFailure("Writing settings", error ? error : EIO);
    configDirty = 0;
  }
  return save();
}
static void requestExit(void) {
  if (syncBusy()) {
    notify("Wait for the phone transfer to finish.");
    return;
  }
  syncStop();
  if (opened >= 0 && !ui.phoneLocked && !updateSteps(0))
    return;
  exitRequested = 1;
  if (commitProgress())
    quit = 1;
}
static void configLoad(void) {
  ui.secondsPerStep = WALKER_DEFAULT_SECONDS_PER_STEP;
#ifdef __NDS__
  ui.walkingEnabled = 1;
  ui.sensorEnabled = 0;
#else
  ui.walkingEnabled = 0;
  ui.sensorEnabled = 1;
#endif
  FILE *f = fopen(CONFIG_PATH, "r");
  if (!f) {
    configDirty = 1;
    return;
  }
  int version = 0;
  char line[160];
  while (fgets(line, sizeof(line), f)) {
    char *p = line;
    while (*p == ' ' || *p == '\t')
      p++;
    char *value = strchr(p, '=');
    if (!value)
      continue;
    long n = strtol(value + 1, 0, 10);
    if (!strncasecmp(p, "CONFIG_VERSION", 14))
      version = (int)n;
    if (!strncasecmp(p, "SECONDS_PER_STEP", 16) && n >= 1 && n <= 86400)
      ui.secondsPerStep = (unsigned)n;
    if (!strncasecmp(p, "STEP_COUNTER", 12))
      ui.walkingEnabled = n != 0;
    if (!strncasecmp(p,"EXPANDED_ITEMS",14))ui.expandedItems=n==1;
    if (!strncasecmp(p,"LANGUAGE=",9) && n>=0 && n<COMPANION_LANGUAGE_COUNT)
      ui.language=(int)n;
    if (!strncasecmp(p, "PEDOMETER", 9))
      ui.sensorEnabled = n != 0;
  }
  fclose(f);
  if (version < 3) {
#ifdef __NDS__
    ui.walkingEnabled = 1;
    ui.sensorEnabled = 0;
#else
    ui.walkingEnabled = 0;
    ui.sensorEnabled = 1;
#endif
    if (version < 2 && ui.secondsPerStep == 1)
      ui.secondsPerStep = WALKER_DEFAULT_SECONDS_PER_STEP;
    configDirty = 1;
  }
#ifdef __NDS__
  ui.sensorEnabled = 0;
#endif
  if (ui.walkingEnabled)
    ui.sensorEnabled = 0;
}
static void result(const char *a, const char *b) {
  message(a);
  snprintf(ui.detail, sizeof(ui.detail), "%s", b);
  ui.screen = UI_RESULT;
  resultReturn = ui.phoneLocked ? UI_LOCKED : opened >= 0 ? UI_HOME : UI_LIST;
  deadline = osGetTime() + 250;
}
static void rememberOriginal(const char *path) {
  for(int i=0;i<recoveryCount;i++)if(!strcmp(recoveryPaths[i],path))return;
  if(recoveryCount<MAX_WALKERS)snprintf(recoveryPaths[recoveryCount++],512,"%.511s",path);
}
static __attribute__((noinline)) void rememberRecovery(const char *path) {
  const char *suffixes[]={".walker.tmp",".walker.bak",".walker.bak.tmp",".walker.replace-old"};
  for(unsigned i=0;i<4;i++)if(ends(path,suffixes[i])) {
    char original[512];size_t length=strlen(path)-strlen(suffixes[i])+7;
    if(length<sizeof(original)){memcpy(original,path,length);original[length]=0;struct stat st;if(stat(original,&st)&&errno==ENOENT)rememberOriginal(original);}
    break;
  }
  const char *folder=strstr(path,"/transfers/backups/");
  if(!folder || !ends(path,".bak"))return;
  const char *base=folder+19,*part=0;
  for(const char *p=base;*p;p++)if(!strncasecmp(p,".walker.",8))part=p;
  if(!part)return;
  const char *kind=part+8;
  if(strncmp(kind,"prelaunch-",10)&&strncmp(kind,"checkout-",9)&&strncmp(kind,"return-",7)&&strncmp(kind,"recovery-",9)&&strncmp(kind,"conflict-",9)&&strncmp(kind,"deleted-",8)&&strncmp(kind,"reward-",7))return;
  char original[512];
  if(snprintf(original,sizeof(original),"%.*s%.*s",(int)(folder-path+1),path,(int)(part-base+7),base)>=(int)sizeof(original))return;
  for(int i=0;i<recoveryCount;i++)if(!strcmp(recoveryPaths[i],original))return;
  if(recoveryCount<MAX_WALKERS)snprintf(recoveryPaths[recoveryCount++],512,"%s",original);
}
static int joinPath(char *out, size_t size, const char *parent, const char *name) {
  size_t length = strlen(parent);
  int written = snprintf(out, size, "%s%s%s", parent,
                         length && parent[length - 1] == '/' ? "" : "/", name);
  return written >= 0 && (size_t)written < size;
}

static int dotEntry(const char *name) {
  return !strcmp(name, ".") || !strcmp(name, "..");
}

static void scanBegin(void) {
  syncStop();
  recoveryCount=0;ui.phoneCount=ui.phoneCursor=0;
  if (directory) {
    closedir(directory);
    directory = 0;
  }
  ui.screen = UI_SCAN;
  ui.count = ui.cursor = ui.page = ui.dirs = ui.files = ui.done = ui.total =
      ui.validation = ui.scanLimited = 0;
  ui.progress = 0;
  ui.loaded = 0;
  folderCount = 1;
  folderIndex = validateIndex = scanPhase = 0;
  opened = -1;
  memset(statuses, 0, sizeof(statuses));
  snprintf(folders[0], sizeof(folders[0]), "%s", scanRoot);
}
static void scanStep(void) {
  if (scanPhase == 0) {
    for (int budget = 0; budget < 28; budget++) {
      if (folderIndex == folderCount) {
        scanPhase = 1;
        ui.validation = 1;
        ui.total = ui.count;
        return;
      }
      if (!directory) {
        directory = opendir(folders[folderIndex % MAX_DIRS]);
        ui.dirs++;
        if (!directory) {
          folderIndex++;
          continue;
        }
      }
      struct dirent *e = readdir(directory);
      if (!e) {
        closedir(directory);
        directory = 0;
        folderIndex++;
        continue;
      }
      if (dotEntry(e->d_name) ||
          (!customScan && e->d_name[0] == '.'))
        continue;
      ui.files++;
      char path[512];
      if (!joinPath(path, sizeof(path), folders[folderIndex % MAX_DIRS], e->d_name)) {
        ui.scanLimited = 1;
        continue;
      }
      struct stat st;
      if (lstat(path, &st))
        continue;
      if (S_ISLNK(st.st_mode))
        continue;
      if (S_ISDIR(st.st_mode)) {
        if (folderCount - folderIndex < MAX_DIRS) {
          snprintf(folders[folderCount % MAX_DIRS], sizeof(folders[0]), "%s", path);
          folderCount++;
        }
        else
          ui.scanLimited = 1;
      } else if(S_ISREG(st.st_mode) && ends(e->d_name,".nds")) {
        unsigned char header[16];FILE *rom=fopen(path,"rb");
        int hgss=rom && fread(header,1,sizeof(header),rom)==sizeof(header) && (!memcmp(header+12,"IPK",3)||!memcmp(header+12,"IPG",3));
        if(rom)fclose(rom);
        if(hgss && ui.phoneCount<MAX_WALKERS){
          char target[512], filename[512];
          size_t stem = strlen(e->d_name) - 4;
          int length = snprintf(filename, sizeof(filename), "saves/%.*s.walker", (int)stem, e->d_name);
          if (length >= 0 && length < (int)sizeof(filename) &&
              joinPath(target, sizeof(target), folders[folderIndex % MAX_DIRS], filename))
            snprintf(phoneTargets[ui.phoneCount++], sizeof(phoneTargets[0]), "%s", target);
        }
      } else if(S_ISREG(st.st_mode) && (ends(e->d_name,".bak") || ends(e->d_name,".tmp") || ends(e->d_name,".replace-old"))) {
        rememberRecovery(path);
      } else if (S_ISREG(st.st_mode) && ends(e->d_name, ".walker")) {
        if (ui.count < MAX_WALKERS)
          snprintf(paths[ui.count++], 512, "%s", path);
        else
          ui.scanLimited = 1;
      }
    }
  } else {
    if (validateIndex < ui.count) {
      WalkerInfo i;
      statuses[validateIndex] =
          leaseInspect(paths[validateIndex], 0) ? 3
          : readFile(paths[validateIndex], scratch) && walkerRead(scratch, &i)
              ? (walkerCanWalk(scratch) ? 1 : 2)
              : 0;
      validateIndex++;
      ui.done = validateIndex;
      ui.progress = ui.count ? (float)validateIndex / ui.count : 1;
    } else {
      ui.screen = UI_LIST;
      ui.selection = 0;
      if (ui.count)
        load(0);
      if (ui.scanLimited)
        message("Some paths exceeded the folder/file limits.");
    }
  }
}
static int compareFolders(const void *left, const void *right) {
  return strcasecmp((const char *)left, (const char *)right);
}

static int browseFolder(const char *path) {
  DIR *listing = opendir(path);
  if (!listing) {
    notify("Could not open that folder.");
    return 0;
  }
  snprintf(folderPath, sizeof(folderPath), "%s", path);
  ui.folderCount = ui.folderCursor = ui.folderLimited = 0;
  ui.folderRevision++;
  struct dirent *entry;
  while ((entry = readdir(listing))) {
    if (dotEntry(entry->d_name))
      continue;
    char child[512];
    if (!joinPath(child, sizeof(child), folderPath, entry->d_name)) {
      ui.folderLimited = 1;
      continue;
    }
    struct stat info;
    if (lstat(child, &info) || !S_ISDIR(info.st_mode))
      continue;
    if (ui.folderCount == MAX_DIRS) {
      ui.folderLimited = 1;
      break;
    }
    snprintf(folders[ui.folderCount++], sizeof(folders[0]), "%s", child);
  }
  closedir(listing);
  qsort(folders, ui.folderCount, sizeof(folders[0]), compareFolders);
  return 1;
}

static void openFolderPicker(void) {
  int previous = ui.screen;
  const char *initial = customScan ? scanRoot : STORAGE_ROOT;
  if (!browseFolder(initial)) {
    if (!strcmp(initial, STORAGE_ROOT) || !browseFolder(STORAGE_ROOT))
      return;
  }
  if (directory) {
    closedir(directory);
    directory = 0;
  }
  pickerReturn = previous;
  ui.screen = UI_FOLDER_PICKER;
}

static void folderPickerInput(u32 down) {
  if (down & KEY_X) {
    if (pickerReturn == UI_SCAN)
      scanBegin();
    else
      ui.screen = UI_LIST;
    return;
  }
  if (down & (KEY_START | KEY_Y)) {
    customScan = (down & KEY_Y) == 0;
    snprintf(scanRoot, sizeof(scanRoot), "%s", customScan ? folderPath : ROMS_ROOT);
    scanBegin();
    return;
  }
  if (down & KEY_B) {
    size_t rootLength = strlen(STORAGE_ROOT);
    if (strlen(folderPath) <= rootLength)
      return;
    char parent[sizeof(folderPath)];
    snprintf(parent, sizeof(parent), "%s", folderPath);
    char *slash = strrchr(parent, '/');
    size_t end = (size_t)(slash - parent);
    parent[end < rootLength ? rootLength : end] = 0;
    browseFolder(parent);
    return;
  }
  if ((down & KEY_UP) && ui.folderCursor > 0)
    ui.folderCursor--;
  if ((down & KEY_DOWN) && ui.folderCursor + 1 < ui.folderCount)
    ui.folderCursor++;
  if ((down & KEY_L) && ui.folderCursor > 0)
    ui.folderCursor = ui.folderCursor >= 6 ? ui.folderCursor - 6 : 0;
  if ((down & KEY_R) && ui.folderCursor + 1 < ui.folderCount)
    ui.folderCursor = ui.folderCursor + 6 < ui.folderCount
                          ? ui.folderCursor + 6 : ui.folderCount - 1;
  if ((down & KEY_A) && ui.folderCount)
    browseFolder(folders[ui.folderCursor]);
}

static void openWalker(void) {
  if (!ui.count)
    return;
  if (leaseInspect(paths[ui.cursor], 0)) {
    opened = ui.cursor;
    ui.phoneLocked = 1;
    ui.loaded = 0;
    dirty = 0;
    memset(&ui.info, 0, sizeof(ui.info));
    ui.screen = UI_LOCKED;
    return;
  }
  ui.phoneLocked = 0;
  if (!load(ui.cursor)) {
    result("This walker could not be opened.",
           "It must be exactly 64 KiB with valid mirrored records.");
    return;
  }
  if (!walkerCanWalk(ee)) {
    result("This walker is not ready.",
           "Register it with HGSS first. A valid uploaded course is "
           "needed for an empty walker to find a companion.");
    return;
  }
  opened = ui.cursor;
  dirty = 0;
  ui.saveError = 0;
  ui.screen = UI_HOME;
  ui.selection = 0;
  /* Rebase the clock before any accrual: closed-app time earns nothing. */
  memcpy(scratch, ee, sizeof(ee));
  walkerResume(ee, now(), ui.secondsPerStep);
  dirty = memcmp(scratch, ee, sizeof(ee)) != 0;
  lastAdvance = now();
  rebaseSensor();
  refresh();
  notify(!ui.info.hasPokemon ? "No partner. Steps still count; send one from HGSS."
         : ui.walkingEnabled ? "Walking started. Sleep counts too."
                           : "Step counter is paused.");
}
static int replaceForLease(const char *a, const char *b) {
  return sdRenameReplace(a, b, &nativeFsError);
}
static void transferredBack(const char *text) {
  ui.phoneLocked = 0;
  if (opened >= 0 && load(opened)) {
    walkerResume(ee, now(), ui.secondsPerStep);
    dirty = 1;
    rebaseSensor();
    lastAdvance = now();
    ui.screen = UI_HOME;
    refresh();
    notify(text);
  } else {
    opened = -1;
    scanBegin();
  }
}
static int beforePhoneCheckout(void) {
  return opened >= 0 && updateSteps(0) && commitProgress();
}
static void onPhoneEvent(int event) {
  if (event == 1) {
    ui.phoneLocked = 1;
    dirty = 0;
    ui.pending = ui.pendingEncounter = 0;
    ui.loaded=0;memset(&ui.info,0,sizeof(ui.info));memset(ee,0xff,sizeof(ee));
  }
  if (event == 2) {
    int wasSync=ui.screen==UI_SYNC;
    transferredBack("Returned from phone. Walker unlocked.");
    if(wasSync && opened>=0 && ui.loaded)ui.screen=UI_SYNC;
  }
}
static void startPhoneSync(void) {
  if (opened < 0)
    return;
  ui.screen = UI_SYNC;
  if (!syncStart(paths[opened], beforePhoneCheckout, onPhoneEvent))
    snprintf(ui.syncStatus, sizeof(ui.syncStatus),
             "Could not start Wi-Fi. Check console network settings.");
}
static void beginWifiSetup(void) {
  int index=opened>=0?opened:ui.cursor;
  if(syncBusy()) { notify("Sync in progress. Wait before changing Wi-Fi."); return; }
  if(ui.phoneLocked || (index>=0 && index<ui.count && leaseInspect(paths[index],0))) {
    notify("Walker is on phone. Return or recover before Wi-Fi setup.");
    return;
  }
  syncStop();
  ndsWifiSetupBegin(&ui);
}
static __attribute__((noinline)) void pollPhoneSync(void) {
  if(ui.screen==UI_WIFI)syncStop();
  else if(ui.screen==UI_SYNC || syncBusy())syncPoll();
  else syncStop();
}
static void classicStep(int button) {
  int32_t previous[WALKER_CLASSIC_STATE];
  memcpy(previous, classic, sizeof(previous));
  uint32_t ms = (uint32_t)osGetTime();
  walkerClassicInput(ee, classic, button, now(), ms, ui.expandedItems);
  ui.classicContrast = classic[20];
  if (classic[10] || classic[19] != previous[19])
    consoleAudioPlay(ee, classic[10], classic[19]);
  classic[10] = 0;
  if (memcmp(previous, classic, sizeof(previous)))
    dirty = 1;
  if (classic[0] == 8 && classic[2] == 1) {
    startPhoneSync();
    return;
  }
  if (classic[0] == 10) {
    classic[0] = 0;
    notify("Use Phone sync to connect a phone companion.");
  }
  walkerClassicFrame(ee, classic, nextClassicPixels, ms, ui.language);
  if (memcmp(classicPixels, nextClassicPixels, sizeof(classicPixels))) {
    memcpy(classicPixels, nextClassicPixels, sizeof(classicPixels));
    ui.classicRevision++;
  }
}

static void homeAction(void) {
  switch (ui.selection) {
  case 0:
    if (ui.phoneLocked || ui.saveError) break;
    if (!walkerCanWalk(ee)) {
      result("Send a Pokémon first.", "Start a stroll from HeartGold or SoulSilver.");
      break;
    }
    memset(classic, 0, sizeof(classic));
    classic[19] = 2;
    classic[20] = 1;
    ui.classicPixels = classicPixels;
    ui.screen = UI_CLASSIC;
    classicStep(-1);
    break;
  case 1:
    updateSteps(1);
    break;
  case 2:
    ui.screen = UI_SETTINGS;
    ui.selection = 0;
    break;
  }
}
static void changeRate(int direction) {
  static const unsigned rates[] = {1, 2, 5, 10, 30, 60, 300, 3600, 86400};
  if (!updateSteps(0))
    return;
  int i = 0;
  while (i < 8 && rates[i] < ui.secondsPerStep)
    i++;
  i += direction;
  if (i < 0)
    i = 0;
  if (i > 8)
    i = 8;
  ui.secondsPerStep = rates[i];
  configDirty = 1;
  notify("Rate changed. Press START to save.");
}
static void changeStepSource(int sensor) {
  if (!updateSteps(0))
    return;
  if (sensor) {
    if (!ui.sensorAvailable) {
      notify("Pedometer unavailable on this device.");
      return;
    }
    ui.sensorEnabled = !ui.sensorEnabled;
    if (ui.sensorEnabled)
      ui.walkingEnabled = 0;
  } else {
    ui.walkingEnabled = !ui.walkingEnabled;
    ui.sensorEnabled = !ui.walkingEnabled && ui.sensorAvailable;
  }
  configDirty = 1;
  walkerResume(ee, now(), ui.secondsPerStep);
  dirty = 1;
  rebaseSensor();
  lastAdvance = now();
  refresh();
  notify(ui.walkingEnabled  ? "Time-based walking enabled."
         : ui.sensorEnabled ? "Pedometer walking enabled."
                            : "Walking paused.");
}
static void closeWalker(void) {
  syncStop();
  opened = -1;
  dirty = 0;
  ui.screen = UI_LIST;
  load(ui.cursor);
  message("");
}
static void back(void) {
  if (ui.saveError) {
    message("Save failed. Y retries; X offers to discard changes.");
    return;
  }
  if (ui.screen == UI_HOME) {
    if (!updateSteps(0))
      return;
    if (dirty) {
      message("Leave without saving?");
      snprintf(ui.detail, sizeof(ui.detail),
               uiLocal("Walking progress and rewards will be discarded. Press START to save and exit."));
      ui.screen = UI_DISCARD_WALKER;
    } else {
      closeWalker();
    }
    return;
  }
  ui.screen = UI_HOME;
  ui.selection = 0;
  refresh();
}
static int backupReturnScreen;
static void refreshBackups(void) {
  ui.backupCount=backupsCount();ui.backupLimited=backupsLimited();
  if(ui.backupIndex>=ui.backupCount)ui.backupIndex=ui.backupCount?ui.backupCount-1:0;
  ui.selection=ui.backupIndex;
  snprintf(ui.backupWalker,sizeof(ui.backupWalker),"%.*s",(int)sizeof(ui.backupWalker)-1,nameOf(backupTarget));
  ui.backupName[0]=ui.backupDetail[0]=0;
  if(ui.backupCount && !backupsDescribe(ui.backupIndex,ui.backupName,sizeof(ui.backupName),ui.backupDetail,sizeof(ui.backupDetail)))
    snprintf(ui.backupDetail,sizeof(ui.backupDetail),"This snapshot could not be read.");
  snprintf(ui.message,sizeof(ui.message),"%s",ui.backupName);
}
static void openBackups(void) {
  if(opened<0)return;
  if(syncBusy()){notify("Wait for the transfer to finish first.");return;}
  if(!ui.phoneLocked && !updateSteps(0))return;
  backupReturnScreen=ui.phoneLocked?UI_LOCKED:UI_SETTINGS;
  syncStop();snprintf(backupTarget,sizeof(backupTarget),"%s",paths[opened]);backupsScan(backupTarget);ui.backupIndex=0;refreshBackups();ui.screen=UI_BACKUPS;
}
static void openGlobalBackups(void) {
  if(!recoveryCount){notify("No recovery snapshots found under /roms.");return;}
  if(syncBusy()){notify("Wait for sync to finish first.");return;}
  backupReturnScreen=UI_LIST;syncStop();
  snprintf(backupTarget,sizeof(backupTarget),"%s",recoveryPaths[0]);
  backupsScan(backupTarget);ui.backupIndex=0;refreshBackups();ui.screen=UI_BACKUPS;
}
static void backupNotice(const char *text) {
  backupsScan(backupTarget);ui.backupIndex=0;refreshBackups();result("Recovery",text);resultReturn=UI_BACKUPS;
}
static int backupInput(u32 down) {
  if(ui.screen!=UI_BACKUPS && ui.screen!=UI_BACKUP_DELETE && ui.screen!=UI_DELETE_ACTIVE && ui.screen!=UI_RECOVER_SAVE && ui.screen!=UI_RESTORE_BACKUP)return 0;
  if((down & KEY_B) && ui.screen==UI_RECOVER_SAVE){backupsScan(backupTarget);ui.backupIndex=0;refreshBackups();ui.screen=UI_BACKUPS;return 1;}
  if(down & KEY_B){int browsing=ui.screen==UI_BACKUPS;ui.screen=browsing?backupReturnScreen:UI_BACKUPS;if(browsing)ui.selection=0;return 1;}
  if(ui.screen==UI_RESTORE_BACKUP) {
    if(down & KEY_X) {
      if(syncBusy()){notify("Wait for sync to finish.");return 1;}
      if(opened>=0 && ui.loaded && !ui.phoneLocked && !updateSteps(0))return 1;
      if(!backupsLoad(ui.backupIndex,scratch)){backupNotice("Cannot read selected recovery copy.");return 1;}
      struct stat st;int status=stat(backupTarget,&st);
      if(leaseInspect(backupTarget,0) || (!status && st.st_size) || (status && errno!=ENOENT)) {
        backupNotice("Phone recovery needs a missing or empty target with no phone lock. Use normal Return for an existing handoff.");return 1;
      }
      int index=-1;for(int i=0;i<ui.count;i++)if(!strcmp(paths[i],backupTarget))index=i;
      if(index<0){if(ui.count>=MAX_WALKERS){backupNotice("Walker list is full.");return 1;}index=ui.count++;snprintf(paths[index],512,"%s",backupTarget);}
      if(!syncStartRecovery(backupTarget,scratch,onPhoneEvent)){backupNotice("Could not start Wi-Fi recovery. Check network settings.");return 1;}
      opened=index;ui.loaded=0;ui.phoneLocked=1;dirty=0;ui.screen=UI_SYNC;
      memset(ee,0xff,sizeof(ee));notify("On the phone choose Return Pokemon. Backup is only used to verify its identity.");
      return 1;
    }
    if(down & KEY_A) {
      if(opened>=0 && !ui.phoneLocked && ui.loaded && !updateSteps(0))return 1;
      if(!backupsLoad(ui.backupIndex,scratch)){backupNotice("This recovery copy could not be read.");return 1;}
      int lock=leaseInspect(backupTarget,0);char error[192],key[37];
      if(lock<0){backupNotice("Phone lock is damaged. Preserve the files for recovery.");return 1;}
      if(lock) {
        if(!walkerTrainerKey(scratch,key)||!leaseMatchesTrainer(backupTarget,key)){backupNotice("Trainer name or ID differs. Restore refused.");return 1;}
        if(!leaseForceUnlock(backupTarget,error,sizeof(error))){backupNotice(error);return 1;}
        if(opened>=0&&!strcmp(paths[opened],backupTarget)){ui.phoneLocked=0;load(opened);dirty=0;}
      }
      if(!backupsRestoreImage(backupTarget,scratch,replaceForLease)){backupNotice("Restore failed. Existing recovery copies kept.");return 1;}
      dirty=0;ui.saveError=ui.phoneLocked=0;opened=-1;scanBegin();notify("Backup restored. Open it from the walker list.");
    }
    return 1;
  }
  if(ui.screen==UI_RECOVER_SAVE) {
    int count=backupsInterruptedCount(backupTarget);
    if((down & (KEY_LEFT|KEY_L)) && ui.backupIndex>0)ui.backupIndex--;
    if((down & (KEY_RIGHT|KEY_R)) && ui.backupIndex+1<count)ui.backupIndex++;
    backupsInterruptedDescribe(backupTarget,ui.backupIndex,ui.backupName,sizeof(ui.backupName),ui.backupDetail,sizeof(ui.backupDetail));
    if(down & KEY_A) {
      if(backupsRestoreInterrupted(backupTarget,ui.backupIndex)){scanBegin();notify("File recovered. Open it from the list.");}
      else notify("Recovery refused. Original copies kept.");
    }
    return 1;
  }
  if((down & KEY_START) && ui.backupCount){ui.screen=UI_RESTORE_BACKUP;return 1;}
  if(down & (KEY_START|KEY_SELECT)) {
    int count=backupsInterruptedCount(backupTarget);
    if(!count){backupNotice("No missing-file recovery is available. Use START on a selected history snapshot to restore it.");return 1;}
    ui.backupIndex=0;ui.backupCount=count;
    backupsInterruptedDescribe(backupTarget,0,ui.backupName,sizeof(ui.backupName),ui.backupDetail,sizeof(ui.backupDetail));
    ui.screen=UI_RECOVER_SAVE;return 1;
  }
  if(ui.screen==UI_DELETE_ACTIVE) {
    if(down & KEY_A) {
      const char *path=backupTarget;
      int current=opened>=0 && !strcmp(paths[opened],path);
      unsigned char *data=current?ee:scratch;
      int locked=leaseInspect(path,0);
      if(locked<0){notify("Phone lock is damaged. Deletion stopped.");return 1;}
      if(locked) {
        /* Keep the verified checkout and zero-length return target. It is not
         * an active console Pokemon; the phone still owns this session. */
        WalkerLease loan;
        if(leaseInspect(path,&loan)!=1 || loan.revoked){notify("Finish recovery before deleting this session.");return 1;}
        ui.phoneLocked=current?1:ui.phoneLocked;
        notify("The Pokémon is on your phone. Return is still available.");
        ui.screen=current?UI_LOCKED:UI_BACKUPS;return 1;
      }
      if(!current && !readFile(path,data)){notify("No active file exists for this recovery history.");return 1;}
      if(!backupsPreserveActive(path,data)){notify("Could not preserve recovery copy. Deletion stopped.");return 1;}
      if(remove(path)){notify("Could not delete active walker. Recovery copy kept.");return 1;}
      if(current || opened<0){opened=-1;dirty=0;ui.loaded=ui.phoneLocked=0;scanBegin();}
      else {backupsScan(backupTarget);refreshBackups();ui.screen=UI_BACKUPS;}
      notify("Active walker deleted. Recovery copy kept.");
    }
    return 1;
  }
  if(ui.screen==UI_BACKUP_DELETE) {
    if(down & KEY_A){if(!backupsDelete(ui.backupIndex))notify("Could not delete this recovery copy.");backupsScan(backupTarget);refreshBackups();ui.screen=UI_BACKUPS;}
    return 1;
  }
  if((down & KEY_Y) && recoveryCount) {
    int index=-1;for(int i=0;i<recoveryCount;i++)if(!strcmp(recoveryPaths[i],backupTarget))index=i;
    snprintf(backupTarget,sizeof(backupTarget),"%.511s",recoveryPaths[(index+1)%recoveryCount]);
    backupsScan(backupTarget);ui.backupIndex=0;refreshBackups();return 1;
  }
  int before=ui.backupIndex;
  if((down & (KEY_UP|KEY_LEFT|KEY_L)) && ui.backupIndex>0)ui.backupIndex--;
  if((down & (KEY_DOWN|KEY_RIGHT|KEY_R)) && ui.backupIndex+1<ui.backupCount)ui.backupIndex++;
  if(before!=ui.backupIndex)refreshBackups();
  if(down & KEY_TOUCH){touchPosition touch;hidTouchRead(&touch);if(touch.py>=124 && touch.py<148)down|=KEY_A;else if(touch.py>=152 && touch.py<176)down|=KEY_X;}
  if((down & KEY_A) && ui.backupCount)ui.screen=UI_BACKUP_DELETE;
  if(down & KEY_X)ui.screen=UI_DELETE_ACTIVE;
  return 1;
}
static void input(u32 down) {
  if (ui.saving)
    return;
  if(ui.screen==UI_LIST && (down&KEY_Y)){
    if(!ui.phoneCount){notify("No HGSS ROM found under /roms. Rescan after adding the destination game.");return;}
    syncStop();ui.phoneCursor=0;ui.screen=UI_PHONE_TARGET;return;
  }
  if(ui.screen==UI_PHONE_TARGET || ui.screen==UI_PHONE_RECEIVE_CONFIRM || ui.screen==UI_COURSE_CONFIRM){
    if(down&KEY_B){ui.screen=ui.screen==UI_PHONE_TARGET?UI_LIST:UI_PHONE_TARGET;return;}
    if(ui.screen==UI_PHONE_TARGET){
      if((down&KEY_UP)&&ui.phoneCursor>0)ui.phoneCursor--;
      if((down&KEY_DOWN)&&ui.phoneCursor+1<ui.phoneCount)ui.phoneCursor++;
      if(down&KEY_A)ui.screen=UI_PHONE_RECEIVE_CONFIRM;
      if(down&KEY_X)ui.screen=UI_COURSE_CONFIRM;
      return;
    }
    if(ui.screen==UI_COURSE_CONFIRM){
      if(down&KEY_A){
        char message[192];int ok=hgssUnlockCourseFile(phoneTargets[ui.phoneCursor],replaceForLease,message,sizeof(message));
        result(ok?"Courses ready":"Course unlock stopped",message);resultReturn=UI_LIST;
      }
      return;
    }
    if(down&KEY_A){
      const char *target=phoneTargets[ui.phoneCursor];struct stat st;int status=stat(target,&st);
      if(leaseInspect(target,0) || (!status&&st.st_size) || (status&&errno!=ENOENT)){
        result("Return destination occupied.","Use normal Return for a phone-owned walker. A different active walker is never overwritten.");resultReturn=UI_LIST;return;
      }
      char parent[512];snprintf(parent,sizeof(parent),"%s",target);char *slash=strrchr(parent,'/');
      if(!slash){notify("Invalid destination.");return;}*slash=0;
      if(mkdir(parent,0777)&&errno!=EEXIST){notify("Cannot create saves folder.");return;}
      int index=-1;for(int i=0;i<ui.count;i++)if(!strcmp(paths[i],target))index=i;
      if(index<0){if(ui.count>=MAX_WALKERS){notify("Walker list is full.");return;}index=ui.count++;snprintf(paths[index],512,"%s",target);}
      if(!syncStartRecovery(target,0,onPhoneEvent)){notify("Could not start Wi-Fi recovery.");return;}
      opened=index;dirty=0;ui.loaded=0;ui.phoneLocked=1;ui.screen=UI_SYNC;memset(ee,0xff,sizeof(ee));
      notify("On phone choose Return Pokemon. The returned file is verified before success.");
    }
    return;
  }
  if(backupInput(down))return;
  if(ui.screen==UI_REWARD_SETTINGS){
    if(down & KEY_B){ui.screen=UI_SETTINGS;return;}
    if(down & (KEY_A|KEY_X)){
      ui.expandedItems=(down&KEY_A)!=0;
      configDirty=1;
      notify(ui.expandedItems?"Expanded Dowsing enabled.":"Original rewards enabled.");
    }
    return;
  }
  if(ui.screen==UI_LIST && (down & KEY_SELECT)){openGlobalBackups();return;}
  if (down & KEY_Y) {
    if (ui.saveError) {
      if (commitProgress()) {
        if (exitRequested) { quit = 1; return; }
        ui.discardPrompt = 0;
        ui.saveError = 0;
        ui.screen = opened >= 0 ? UI_HOME : UI_LIST;
        if (opened >= 0)
          refresh();
        notify("Saved. Your progress is safe.");
      }
      return;
    }
  }
  if (ui.saveError) {
    if (!ui.discardPrompt) {
      if (down & (KEY_LEFT | KEY_UP))
        ui.saveChoice = 0;
      if (down & (KEY_RIGHT | KEY_DOWN))
        ui.saveChoice = 1;
      if ((down & KEY_X) || ((down & KEY_A) && ui.saveChoice == 1)) {
        ui.discardPrompt = 1;
      } else if ((down & KEY_A) && ui.saveChoice == 0) {
        if (commitProgress()) {
          if (exitRequested) { quit = 1; return; }
          ui.saveError = 0;
          ui.screen = opened >= 0 ? UI_HOME : UI_LIST;
          if (opened >= 0)
            refresh();
          notify("Saved. Your progress is safe.");
        }
      }
    } else if (down & KEY_A) {
      ui.discardPrompt = 0;
      if (exitRequested)
        configDirty = 0;
      exitRequested = 0;
      dirty = 0;
      ui.saveError = 0;
      if (!load(opened) || !walkerCanWalk(ee))
        scanBegin();
      else {
        walkerResume(ee, now(), ui.secondsPerStep);
        dirty = 1;
        lastAdvance = now();
        ui.screen = UI_HOME;
      }
    } else if (down & KEY_B) {
      ui.discardPrompt = 0;
    }
    return;
  }
#ifdef __NDS__
  if (ui.screen == UI_WIFI) {
    if (ndsWifiSetupInput(&ui, down)) {
      ui.screen = opened < 0 ? UI_LIST : ui.phoneLocked ? UI_LOCKED : UI_SETTINGS;
      ui.selection = ui.wifiAvailable ? 4 : 0;
    }
    return;
  }
  if (ui.wifiAvailable && (ui.screen == UI_LIST || ui.screen == UI_LOCKED) && (down & KEY_Y)) {
    beginWifiSetup();
    return;
  }
#endif
  if (ui.phoneLocked && ui.screen != UI_SYNC && ui.screen != UI_LOCKED &&
      ui.screen != UI_FORCE && ui.screen != UI_RESULT)
    ui.screen = UI_LOCKED;
  if (ui.screen == UI_LOCKED) {
    if (down & KEY_START) { requestExit(); return; }
    if(down & KEY_R){openBackups();return;}
    if (down & KEY_A)
      startPhoneSync();
    if (down & KEY_X)
      ui.screen = UI_FORCE;
    if (down & KEY_B) {
      syncStop();
      opened = -1;
      ui.phoneLocked = 0;
      ui.screen = UI_LIST;
    }
    return;
  }
  if (ui.screen == UI_FORCE) {
    if (down & KEY_B)
      ui.screen = UI_LOCKED;
    if (down & KEY_A) {
      char error[192];
      if (leaseForceUnlock(paths[opened], error, sizeof(error)))
        transferredBack("Recovered. Old phone session revoked.");
      else
        result("Recovery could not finish.", error);
    }
    return;
  }
  if (ui.screen == UI_SYNC) {
    if (down & KEY_X && ui.phoneLocked)
      ui.screen = UI_FORCE;
    if (down & KEY_B)
      ui.screen = ui.phoneLocked ? UI_LOCKED : UI_HOME;
    if (down & KEY_START)
      requestExit();
    return;
  }
  if (ui.screen == UI_FOLDER_PICKER) {
    folderPickerInput(down);
    return;
  }
  if ((ui.screen == UI_LIST || ui.screen == UI_SCAN) && (down & KEY_X)) {
    openFolderPicker();
    return;
  }
  if (down & KEY_START) {
    requestExit();
    return;
  }
  if (ui.screen == UI_DISCARD_WALKER) {
    if (down & KEY_A)
      closeWalker();
    else if (down & KEY_B) {
      ui.screen = UI_HOME;
      message("");
    }
    return;
  }
  if (ui.screen == UI_SCAN)
    return;
  if (ui.screen == UI_LIST) {
    int old = ui.cursor;
    if ((down & KEY_DOWN) && ui.cursor + 1 < ui.count)
      ui.cursor++;
    if ((down & KEY_UP) && ui.cursor > 0)
      ui.cursor--;
    if (down & KEY_R)
      ui.cursor = ui.cursor + 7 < ui.count ? ui.cursor + 7
                  : ui.count               ? ui.count - 1
                                           : 0;
    if (down & KEY_L)
      ui.cursor = ui.cursor > 7 ? ui.cursor - 7 : 0;
    if (down & KEY_TOUCH) {
      touchPosition p;
      hidTouchRead(&p);
      if (p.py >= 43 && p.py < 211) {
        int n = ui.page + (p.py - 43) / 24;
        if (n < ui.count) {
          ui.cursor = n;
          down |= KEY_A;
        }
      }
    }
    ui.page = ui.cursor / 7 * 7;
    if (old != ui.cursor)
      load(ui.cursor);
    if (down & KEY_A)
      openWalker();
    return;
  }
  if (ui.screen == UI_RESULT) {
    if ((down & (KEY_A | KEY_B)) && osGetTime() >= deadline) {
      ui.screen = resultReturn;
      if (opened >= 0)
        updateSteps(0);
      else if (ui.count)
        load(ui.cursor);
      message("");
    }
    return;
  }
  if (down & KEY_B) {
    back();
    return;
  }
  if (ui.screen == UI_CLASSIC) {
    int button = (down & KEY_LEFT) ? 0 : (down & KEY_A) ? 1 : (down & KEY_RIGHT) ? 2 : -1;
    if (down & KEY_TOUCH) {
      touchPosition p;
      touchRead(&p);
      WalkerShellLayout shell = walkerShellLayout(256, 192);
      int pressed = walkerShellButton(&shell, p.px, p.py);
      if (pressed >= 0) button = pressed;
    }
    classicStep(button);
    return;
  }
  if (ui.screen == UI_HOME) {
    if ((down & (KEY_LEFT | KEY_UP)) && ui.selection > 0) ui.selection--;
    if ((down & (KEY_RIGHT | KEY_DOWN)) && ui.selection < 2) ui.selection++;
    if (down & KEY_TOUCH) {
      touchPosition p;
      hidTouchRead(&p);
      if (p.py >= 36 && p.py < 156) {
        ui.selection = (p.py - 36) / 40;
        down |= KEY_A;
      }
    }
    if (down & KEY_A) homeAction();
  } else if (ui.screen == UI_SETTINGS) {
    int languageRow = (ui.wifiAvailable ? 5 : 4);
    if(down & KEY_SELECT){ui.screen=UI_REWARD_SETTINGS;return;}
    if(down & KEY_X){openBackups();return;}
    if ((down & KEY_UP) && ui.selection > 0)
      ui.selection--;
    if ((down & KEY_DOWN) && ui.selection < languageRow)
      ui.selection++;
    if (down & KEY_TOUCH) {
      touchPosition p;
      touchRead(&p);
      if (p.py >= 156 && p.py < 177) {
        openBackups();
        return;
      }
      if (p.py >= 32 && p.py < 32 + (languageRow+1)*20) {
        ui.selection = (p.py - 32) / 20;
        down |= ui.selection != 2 ? KEY_A : p.px < 128 ? KEY_LEFT : KEY_RIGHT;
      }
    }
    if (ui.selection == languageRow && (down & (KEY_A | KEY_LEFT | KEY_RIGHT))) {
      int direction = (down & KEY_LEFT) ? -1 : 1;
      ui.language = (ui.language + direction + COMPANION_LANGUAGE_COUNT) % COMPANION_LANGUAGE_COUNT;
      configDirty = 1;
      if (configSave()) configDirty = 0;
      else saveFailure("Writing settings", errno ? errno : EIO);
      return;
    }
    if (ui.selection < 2 && (down & (KEY_A | KEY_LEFT | KEY_RIGHT)))
      changeStepSource(ui.selection == 1);
    if (ui.selection == 2 && (down & KEY_LEFT))
      changeRate(-1);
    if (ui.selection == 2 && (down & KEY_RIGHT))
      changeRate(1);
    if (ui.selection == 3 && (down & KEY_A))
      startPhoneSync();
#ifdef __NDS__
    if (ui.selection == 4 && ui.wifiAvailable && (down & KEY_A)) {
      beginWifiSetup();
    }
#endif
  }
}
int main(void) {
  if (!uiInit())
    return 1;
  consoleAudioInit();
  ui.paths = paths;ui.phonePaths=phoneTargets;
  ui.folderPaths = folders;ui.folderPath = folderPath;ui.scanRoot = scanRoot;
  ui.statuses = statuses;
  ui.ee = ee;
#ifdef __NDS__
  ui.wifiAvailable = ndsWifiAvailable();
#else
  ui.sensorAvailable = R_SUCCEEDED(ptmuInit());
#endif
  configLoad();
  leaseSetReplace(replaceForLease);
  hidSetRepeatParameters(20, 6);
  scanBegin();
#ifdef __NDS__
  if (!ndsStorageReady())
    result(
        "Storage unavailable.",
        "Launch with working DLDI/SD access. The app needs access to your storage.");
#endif
  while (aptMainLoop() && !quit) {
    hidScanInput();
    u32 down = hidKeysDown() | (hidKeysDownRepeat() &
                                (KEY_UP | KEY_DOWN | KEY_LEFT | KEY_RIGHT));
    bool wasClassic = ui.screen == UI_CLASSIC;
    input(down);
    if (wasClassic && ui.screen != UI_CLASSIC)
      consoleAudioStop();
    /* START has already saved and verified. Do not advance walking or start
     * another write after the user has requested a successful exit. */
    if (quit)
      break;
    if (ui.screen == UI_SCAN)
      scanStep();
    /* Wi-Fi scanning must never accept a background handoff. Keep polling a
     * started response after a normal screen transition until it is drained. */
    pollPhoneSync();
#ifdef __NDS__
    ndsWifiSetupPoll(&ui);
#endif
    if (ui.screen == UI_SYNC) {
      snprintf(ui.syncAddress, sizeof(ui.syncAddress), "%s", syncAddress());
      snprintf(ui.syncStatus, sizeof(ui.syncStatus), "%s", syncStatus());
    }
    if (opened >= 0 && !ui.phoneLocked) {
      uint32_t stamp = now();
      if (ui.walkingEnabled && stamp != lastAdvance) {
        memcpy(scratch, ee, sizeof(ee));
        WalkerReport progress;
        walkerAdvance(ee, stamp, ui.secondsPerStep, &progress);
        if (memcmp(scratch, ee, sizeof(ee)))
          dirty = 1;
        lastAdvance = stamp;
        if (progress.encounters)
          notify("A wild visitor is waiting!");
        else if (progress.items)
          notify("Your Pokémon found an item!");
      }
      if (ui.sensorEnabled && stamp != lastAdvance) {
        sampleSensor();
        lastAdvance = stamp;
      }
      /* EEPROM validation and text decoding only need to run when the
       * displayed second changes; action handlers refresh after edits. */
      if (stamp != ui.now)
        refresh();
    }
    uiUpdateClock(&ui, osGetTime());
    ui.frame++;
    uiBegin(0);
    uiTop(&ui);
    uiBegin(1);
    uiBottom(&ui);
    uiEnd();
  }
  syncStop();
  if (directory)
    closedir(directory);
#ifndef __NDS__
  if (ui.sensorAvailable)
    ptmuExit();
#endif
  consoleAudioExit();
  uiExit();
  return 0;
}
