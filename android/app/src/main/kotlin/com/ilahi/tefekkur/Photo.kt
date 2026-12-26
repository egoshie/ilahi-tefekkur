package com.ilahi.tefekkur

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import androidx.exifinterface.media.ExifInterface
import java.io.ByteArrayOutputStream

object Photo {
    fun jpeg(input:ByteArray):ByteArray? {
        if(input.size !in 1..15728640) return null
        val options=BitmapFactory.Options().apply { inJustDecodeBounds=true }
        BitmapFactory.decodeByteArray(input,0,input.size,options)
        val edge=maxOf(options.outHeight,options.outWidth)
        if (options.outHeight <= 0 || options.outWidth <= 0 || edge > 32000 ||
            options.outHeight.toLong()*options.outWidth > 120000000) return null
        options.inJustDecodeBounds=false
        while (edge/options.inSampleSize > 2048) options.inSampleSize *= 2
        val src=BitmapFactory.decodeByteArray(input,0,input.size,options) ?: return null
        try {
            val meta=runCatching { ExifInterface(input.inputStream()) }.getOrNull()
            val matrix=Matrix().apply {
                if(meta?.isFlipped == true) postScale(-1f,1f)
                postRotate(meta?.rotationDegrees?.toFloat() ?: 0f)
            }
            val image=Bitmap.createBitmap(src,0,0,src.width,src.height,matrix,true)
            try {
                val output=ByteArrayOutputStream()
                return if(image.compress(Bitmap.CompressFormat.JPEG,92,output)) output.toByteArray() else null
            } finally { if(image !== src) image.recycle() }
        } finally { src.recycle() }
    }
}
