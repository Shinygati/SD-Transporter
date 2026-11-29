#ifndef UI_H
#define UI_H
#include "walkerfile.h"
enum {
    UI_SCAN,
    UI_LIST,
    UI_FOLDER_PICKER,
    UI_HOME,
    UI_CLASSIC,
    UI_RADAR,
    UI_DOWSE,
    UI_BATTLE,
    UI_PACK,
    UI_REPLACE,
    UI_CARD,
    UI_SETTINGS,
    UI_RESULT,
    UI_DISCARD_WALKER,
    UI_SYNC,
    UI_LOCKED,
    UI_FORCE,
    UI_WIFI,
    UI_BACKUPS, UI_BACKUP_DELETE, UI_DELETE_ACTIVE, UI_RECOVER_SAVE, UI_RESTORE_BACKUP, UI_REWARD_SETTINGS, UI_PHONE_TARGET, UI_PHONE_RECEIVE_CONFIRM, UI_COURSE_CONFIRM
};
typedef struct {
    int screen, cursor, count, page, selection, selectedPatch, activePatch, attempts, round, rounds;
    int validation, done, total, dirs, files, scanLimited, saveError, loaded, replaceKind;
    unsigned secondsPerStep, frame, now, pending, itemChoice, pendingEncounter;
    int discardPrompt, saveChoice, walkingEnabled, sensorEnabled, sensorAvailable, phoneLocked;
    char syncAddress[48], syncStatus[160];
    char saveStage[64], saveReason[160];
    float progress;
    char message[160], detail[192], filename[160], toast[160];
    uint64_t toastUntil, clockMs;
    int toastScreen;
    const char (*paths)[512], (*folderPaths)[512];
    const char *scanRoot, *folderPath;
    int folderCount, folderCursor, folderLimited;
    unsigned folderRevision;
    const uint8_t *statuses, *ee;
    WalkerInfo info;
    WalkerBattle battle;
    int wifiAvailable, wifiPhase, wifiCursor, wifiCount, wifiKeyCursor;
    char wifiNames[32][33], wifiMessage[160], wifiKey[33];
    unsigned char wifiSecurity[32];
    char wifiSsid[33];
    int wifiTextPage;
    const char (*phonePaths)[512];
    int phoneCount, phoneCursor;
    int expandedItems;
    int backupIndex, backupCount, backupLimited;
    char backupName[160], backupDetail[96], backupWalker[160];
    int saving;
    const uint8_t *classicPixels;
    unsigned classicRevision;
    int classicContrast;
    int language;
} UIState;
const char *uiLocal(const char *text);
int uiInit(void);
void uiExit(void);
void uiBegin(int bottom);
void uiEnd(void);
void uiNotify(UIState *, const char *, uint64_t);
void uiUpdateClock(UIState *, uint64_t);
void uiTop(const UIState *);
void uiBottom(const UIState *);
#endif
