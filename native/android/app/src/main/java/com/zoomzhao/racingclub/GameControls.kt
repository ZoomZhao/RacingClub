package com.zoomzhao.racingclub

import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.dp

/** Cream or champagne-gold key with a warm wood lip; pressing sinks it onto the lip. */
internal fun Modifier.gameControlFace(pressed:Boolean=false,gold:Boolean=false)=drawBehind {
    val r=10.dp.toPx();val lip=2.dp.toPx();val sink=if(pressed)lip else 0f
    val face=Rect(0f,sink,size.width,size.height-lip+sink)
    val lipColor=if(gold)Color(0xffa3721f)else Color(0xff967142)
    val borderColor=if(gold)Color(0xffc28e35)else Color(0xffb59160)
    val gradient=if(gold){
        if(pressed)listOf(Color(0xffedd28e),Color(0xfff6dfa3))else listOf(Color(0xfffff4d2),Color(0xfff2c772))
    }else{
        if(pressed)listOf(Color(0xffefe2c6),Color(0xfff7eedb))else listOf(Color(0xfffffefb),Color(0xfff4e8d2))
    }
    drawRoundRect(lipColor,Offset(0f,lip),Size(size.width,size.height-lip),CornerRadius(r))
    drawRoundRect(Brush.verticalGradient(gradient),face.topLeft,face.size,CornerRadius(r))
    drawRoundRect(Color.White.copy(alpha=.65f),Offset(face.left+1.dp.toPx(),face.top+1.dp.toPx()),Size((face.width-2.dp.toPx()).coerceAtLeast(0f),(face.height-2.dp.toPx()).coerceAtLeast(0f)),CornerRadius((r-1.dp.toPx()).coerceAtLeast(0f)),style=Stroke(1.dp.toPx()))
    drawRoundRect(borderColor,face.topLeft,face.size,CornerRadius(r),style=Stroke(1.dp.toPx()))
}
