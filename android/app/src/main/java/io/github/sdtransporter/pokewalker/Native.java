package io.github.sdtransporter.pokewalker;

final class Native {
    static { System.loadLibrary("walker"); }
    static final int REGISTERED=0,HAS_POKEMON=1,TOTAL=2,STROLL=3,TODAY=4,WATTS=5,SPECIES=6,LEVEL=7,BOND=8,POKEMON_COUNT=9,ITEM_COUNT=10,VISITOR=11;
    static native long[] info(byte[] ee);
    static native boolean walkable(byte[] ee);
    /** Repairs mirrored records in place; false if the walker must not be saved. */
    static native boolean check(byte[] ee);
    private static native String walkerText(byte[] ee,int kind);
    static String text(byte[] ee,int kind) {
        String value = walkerText(ee,kind);
        return kind == 3 ? CompanionLanguage.get(value) : value;
    }
    private static native String speciesLocalized(int id, int language);
    static String species(int id) { return speciesLocalized(id, CompanionLanguage.selectedIndex()); }
    private static native String itemLocalized(int id, int language);
    static String item(int id) { return itemLocalized(id, CompanionLanguage.selectedIndex()); }
    static native int resume(byte[] ee,long now,int rate);
    static native int timer(byte[] ee,long now,int rate);
    static native int physical(byte[] ee,long now,long steps);
    static native int command(byte[] ee,int op,int arg);
    static native int[] encounter(byte[] ee);
    static native void battle(byte[] ee,int[] state,int action);
    static long now() {return Math.max(0,System.currentTimeMillis()/1000L-946684800L);}
    static native byte[] peerExport(byte[] own);
    static native byte[] peerImport(byte[] packet);
    static native int[] friendlyStart(byte[] a,byte[] b,int seed);
    static native boolean friendlyTurn(byte[] a,byte[] b,int[] board,int choiceA,int choiceB);
    private static native byte[] friendlyFrameLocalized(byte[] a,byte[] b,int[] board,int side,int selected,long ms, int language);
    static byte[] friendlyFrame(byte[] a,byte[] b,int[] board,int side,int selected,long ms) {
        return friendlyFrameLocalized(a, b, board, side, selected, ms, CompanionLanguage.selectedIndex());
    }
    private static native String moveNameLocalized(int id, int language);
    static String moveName(int id) { return moveNameLocalized(id, CompanionLanguage.selectedIndex()); }
    static native int[] menuIcon(int kind);
    static native int visit(byte[] own,byte[] peer,long now,int[] details);
    private static native byte[] visitFrameLocalized(byte[] own,int[] details,int frame, int language);
    static byte[] visitFrame(byte[] own,int[] details,int frame) {
        return visitFrameLocalized(own, details, frame, CompanionLanguage.selectedIndex());
    }
    static native void classicInput(byte[] data,int[] state,int button,long now,long ms,boolean expanded);
    private static native byte[] classicFrameLocalized(byte[] data,int[] state,long ms, int language);
    static byte[] classicFrame(byte[] data,int[] state,long ms) {
        return classicFrameLocalized(data, state, ms, CompanionLanguage.selectedIndex());
    }
    static native short[] classicSound(byte[] data,int score);
    private Native() {}
}
