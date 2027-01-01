package cn.kairox.leaf;

import android.graphics.Bitmap;
import android.graphics.Matrix;
import android.graphics.Rect;
import android.graphics.pdf.PdfRenderer;
import android.graphics.pdf.RenderParams;
import android.os.Build;
import android.os.ext.SdkExtensions;

final class PdfPagePainter {
    // RenderParams.FLAG_RENDER_STAMP_ANNOTATIONS is named in SDK 36.1.
    private static final int STAMP_ANNOTATIONS = 8;

    static void draw(PdfRenderer.Page page, Bitmap bitmap, Matrix transform) {
        if (Build.VERSION.SDK_INT >= 35 &&
                SdkExtensions.getExtensionVersion(Build.VERSION_CODES.S) >= 18) {
            if (transform == null) {
                transform = new Matrix();
                transform.setScale((float) bitmap.getWidth() / page.getWidth(),
                        (float) bitmap.getHeight() / page.getHeight());
            }
            Rect clip = new Rect(0, 0, bitmap.getWidth(), bitmap.getHeight());
            RenderParams params = new RenderParams.Builder(PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    .setRenderFlags(STAMP_ANNOTATIONS).build();
            page.render(bitmap, clip, transform, params);
            return;
        }
        page.render(bitmap, null, transform, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);
    }
}
