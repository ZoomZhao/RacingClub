package com.zoomzhao.racingclub

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import kotlin.math.*

private fun tint(d:Difficulty)=Color(android.graphics.Color.parseColor(d.color))
/** Difficulty hue darkened just enough to read at 4.5:1 across the cream card face. */
private fun ink(d:Difficulty)=Color(readableInk(android.graphics.Color.parseColor(d.color).toLong() and 0xffffffffL,PlaqueFaceLight,PlaqueFaceDeep))

/** Chapter tab: top ribbon stripe, swallowtail Roman numeral over name and range, gold trim when active. */
@Composable internal fun DifficultyPlaque(d:Difficulty,index:Int,active:Boolean,modifier:Modifier,onClick:()->Unit) {
    val color=tint(d);val shape=RoundedCornerShape(12.dp)
    val fontScale=LocalDensity.current.fontScale
    val range="${d.firstLevel.toString().padStart(2,'0')}–${d.lastLevel}"
    Box(modifier.height((44f+max(0f,fontScale-1f)*24f).dp).clip(shape).drawBehind {
        val r=12.dp.toPx();val bar=2.5.dp.toPx()
        if(active){
            drawRoundRect(Brush.verticalGradient(listOf(color.copy(alpha=.94f),color)),cornerRadius=CornerRadius(r))
            drawRect(Color(0xfff2c36b),Offset(0f,size.height-bar),Size(size.width,bar))
        }else{
            drawRoundRect(Brush.verticalGradient(listOf(Color(0xfffffef9),Color(0xfff7edda))),cornerRadius=CornerRadius(r))
            drawRect(color,Offset.Zero,Size(size.width,bar))
        }
    }.border(1.dp,if(active)Color(0xffffe8b0).copy(alpha=.48f)else Color(0xffd4be98),shape).clickable(role=Role.Tab,onClick=onClick).semantics{contentDescription="难度 ${d.label} ${d.originalLabel}";stateDescription="$range，${if(active)"已选择"else"未选择"}";selected=active}) {
        Row(Modifier.fillMaxSize().padding(horizontal=6.dp,vertical=4.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp,Alignment.CenterHorizontally)) {
            Box(Modifier.size(18.dp,22.dp).drawBehind {
                val flag=Path().apply{moveTo(0f,0f);lineTo(size.width,0f);lineTo(size.width,size.height);lineTo(size.width/2,size.height*.78f);lineTo(0f,size.height);close()}
                if(active)drawPath(flag,Brush.verticalGradient(listOf(Color(0xffffeaa9),Color(0xffeaba63))))
                else drawPath(flag,color)
            },contentAlignment=Alignment.Center){
                Text(listOf("I","II","III","IV","V")[index],fontSize=(10f/fontScale).sp,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,color=if(active)ink(d) else Color(0xfffff7e0),maxLines=1,modifier=Modifier.padding(bottom=2.dp))
            }
            Column(verticalArrangement=Arrangement.Center) {
                Text(d.label,fontSize=13.sp,lineHeight=14.sp,fontWeight=FontWeight.Bold,color=if(active)Color(0xfffffbed) else ink(d),maxLines=1)
                if(fontScale<=1.15f)Text(range,fontSize=10.sp,lineHeight=11.sp,fontWeight=FontWeight.SemiBold,color=if(active)Color(0xfffff4d4)else Color(0xff766246),maxLines=1)
            }
        }
    }
}

/** Level card: wood-rimmed ivory plaque with distinct solved, in-progress, and featured states. */
@Composable internal fun ChallengePlaque(s:GameState,l:Level,d:Difficulty,height:Dp,modifier:Modifier=Modifier) {
    val inProgress=s.inProgress(l.id);val done=s.solved(l.id)&&!inProgress;val best=s.best(l.id)
    val fontScale=LocalDensity.current.fontScale;val shape=RoundedCornerShape(11.dp)
    val recommended=s.recommendedLevel().id==l.id
    val highlight=recommended&&(!done||inProgress)
    val amber=Color(InProgressInk)
    val borderColor=when{
        highlight->Color(0xff13392c)
        inProgress->Color(0xffd3963a)
        done->Color(0xff8eb088)
        else->Color(0xffc5a77b)
    }
    BoxWithConstraints(modifier.height(height).clip(shape).drawBehind {
        val r=11.dp.toPx();val inset=3.dp.toPx()
        val gradient=when{
            highlight->listOf(Color(0xff2b634d),Color(0xff163e30))
            inProgress->listOf(Color(0xfffffaf0),Color(0xfffceac6))
            done->listOf(Color(0xfff7faf2),Color(0xffe8f1e1))
            else->listOf(Color(0xfffffef9),Color(0xfff8eedb))
        }
        drawRoundRect(Brush.verticalGradient(gradient),cornerRadius=CornerRadius(r))
        val innerColor=if(highlight)Color(0xfff4d088).copy(alpha=.58f)else Color(0xfffffdf8).copy(alpha=.88f)
        if(size.width>inset*2 && size.height>inset*2){
            drawRoundRect(innerColor,Offset(inset,inset),Size(size.width-inset*2,size.height-inset*2),CornerRadius((r-inset).coerceAtLeast(2f)),style=Stroke(1.dp.toPx()))
        }
    }.border(if(highlight||inProgress)1.5.dp else 1.2.dp,borderColor,shape).clickable(role=Role.Button){s.start(l)}.semantics{contentDescription="进入挑战 ${l.number}";stateDescription=(if(done)"已完成"else if(inProgress)"进行中"else"未开始")+if(recommended)"，推荐挑战"else""}) {
        val compact=maxWidth<100.dp||fontScale>1.15f
        if(highlight){
            Box(Modifier.align(Alignment.TopEnd).padding(end=7.dp).size(15.dp,20.dp).drawBehind {
                val flag=Path().apply{moveTo(0f,0f);lineTo(size.width,0f);lineTo(size.width,size.height);lineTo(size.width/2,size.height*.78f);lineTo(0f,size.height);close()}
                drawPath(flag,Brush.verticalGradient(listOf(Color(0xffffe39b),Color(0xffeab65b))))
            },contentAlignment=Alignment.Center){
                Text("▶",fontSize=7.sp,fontWeight=FontWeight.Bold,color=Color(0xff1f4937),modifier=Modifier.padding(bottom=2.dp))
            }
        }
        Column(Modifier.fillMaxSize().padding(start=8.dp,end=7.dp,top=4.dp,bottom=4.dp),verticalArrangement=Arrangement.SpaceBetween){
            Row(Modifier.fillMaxWidth().weight(1f),verticalAlignment=Alignment.CenterVertically){
                Text(l.number,fontSize=(22/fontScale.coerceAtMost(1.2f)).sp,lineHeight=24.sp,fontWeight=FontWeight.Bold,fontFamily=FontFamily.Serif,color=if(highlight)Color(0xfffff8dd)else Green,maxLines=1)
                Spacer(Modifier.weight(1f))
                if(!highlight){
                    if(done||inProgress){
                        Box(Modifier.size(18.dp).background(if(done)Color(0xff235741)else Color(0xffcf8a29),CircleShape),contentAlignment=Alignment.Center){
                            Icon(if(done)Icons.Default.Check else Icons.Default.Schedule,null,Modifier.size(11.dp),tint=if(done)Color(0xffffe6a6)else Color(0xfffffaf0))
                        }
                    }else{
                        Box(Modifier.size(18.dp).background(Color(0xffeaddc4).copy(alpha=.7f),CircleShape),contentAlignment=Alignment.Center){
                            Icon(Icons.AutoMirrored.Filled.ArrowForward,null,Modifier.size(11.dp),tint=Brown)
                        }
                    }
                }
            }
            val details=if(best!=null)"%02d:%02d.%02d".format(best.millis/60000,best.millis/1000%60,best.millis%1000/10)else if(compact)"${l.requiredPieces.size}块 ·${l.sequence.size}跨"else"${l.requiredPieces.size} 块 · ${l.sequence.size} 跨"
            val pillBg=when{
                highlight->Color(0xffffe8af).copy(alpha=.16f)
                inProgress->Color(0xffd28d2c).copy(alpha=.18f)
                done->Color(0xff275c44).copy(alpha=.12f)
                else->Color(0xffe0cba7).copy(alpha=.44f)
            }
            Box(Modifier.background(pillBg,RoundedCornerShape(50)).padding(horizontal=6.dp,vertical=1.dp)) {
                if(done)Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)){
                    Text("已完成",fontSize=9.5.sp,lineHeight=11.sp,fontWeight=FontWeight.Bold,color=if(highlight)Color(0xffffe3a4)else Green,maxLines=1)
                    if(best!=null)Text(details,fontSize=9.5.sp,lineHeight=11.sp,color=if(highlight)Color(0xffffe3a4)else Green,maxLines=1,overflow=TextOverflow.Ellipsis)
                }else if(inProgress)Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)){
                    Text("进行中",fontSize=9.5.sp,lineHeight=11.sp,fontWeight=FontWeight.Bold,color=if(highlight)Color(0xffffe3a4)else amber,maxLines=1)
                    if(!compact)Text(details,fontSize=9.5.sp,lineHeight=11.sp,color=if(highlight)Color(0xffffe3a4)else Brown,maxLines=1,overflow=TextOverflow.Ellipsis)
                }else Text(if(best!=null)"最佳 $details" else details,fontSize=9.5.sp,lineHeight=11.sp,fontWeight=FontWeight.SemiBold,color=if(highlight)Color(0xffffe3a4)else Color(0xff6d563a),maxLines=1,overflow=TextOverflow.Ellipsis)
            }
        }
    }
}
