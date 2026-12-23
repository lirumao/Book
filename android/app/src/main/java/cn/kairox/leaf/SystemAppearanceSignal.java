package cn.kairox.leaf;

import android.content.res.Configuration;
import java.util.function.Consumer;

/** Map only the night bits; car/desk/VR type flags must not affect appearance. */
final class SystemAppearanceSignal {
 private String last;

 static String read(int uiMode){
  switch(uiMode & Configuration.UI_MODE_NIGHT_MASK){
   case Configuration.UI_MODE_NIGHT_YES:return "dark";
   case Configuration.UI_MODE_NIGHT_NO:return "light";
   default:return null;
  }
 }

 void publish(String value,Consumer<String> listener){
  if(value==null||value.equals(last))return;
  last=value;
  listener.accept(value);
 }

 void reset(){last=null;}
}
