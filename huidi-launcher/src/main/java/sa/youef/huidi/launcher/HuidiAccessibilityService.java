package sa.youef.huidi.launcher;

import android.accessibilityservice.AccessibilityService;
import android.view.accessibility.AccessibilityEvent;

/** Optional system navigation bridge. The user must enable it in Android Settings. */
public final class HuidiAccessibilityService extends AccessibilityService {
    private static volatile HuidiAccessibilityService instance;
    @Override protected void onServiceConnected(){super.onServiceConnected();instance=this;}
    @Override public void onAccessibilityEvent(AccessibilityEvent event){}
    @Override public void onInterrupt(){}
    @Override public void onDestroy(){if(instance==this)instance=null;super.onDestroy();}
    public static boolean perform(String command){
        HuidiAccessibilityService s=instance;if(s==null)return false;
        if("home".equals(command))return s.performGlobalAction(GLOBAL_ACTION_HOME);
        if("back".equals(command))return s.performGlobalAction(GLOBAL_ACTION_BACK);
        if("recents".equals(command))return s.performGlobalAction(GLOBAL_ACTION_RECENTS);
        return false;
    }
}