package com.zoomzhao.racingclub

import androidx.compose.animation.core.Animatable
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.*
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalContext
import android.database.ContentObserver
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.zIndex
import androidx.compose.ui.Alignment
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.unit.*
import androidx.activity.compose.BackHandler
import kotlinx.coroutines.delay
import kotlin.math.*

internal val Green=Color(0xff254c3b);internal val Paper=Color(0xfff8f5ed);internal val Brown=Color(0xff78543b)
private fun nativeColor(s:String)=Color(android.graphics.Color.parseColor(s))
private fun readable(s:String,vararg on:Long)=Color(readableInk(android.graphics.Color.parseColor(s).toLong() and 0xffffffffL,*on))
private fun clock(ms:Long)="%02d:%02d.%02d".format(ms/60000,ms/1000%60,ms%1000/10)
private val LocalReducedMotion=staticCompositionLocalOf { false }

@Composable private fun systemReducedMotion():Boolean {
    val resolver=LocalContext.current.contentResolver
    fun disabled()=Settings.Global.getFloat(resolver,Settings.Global.ANIMATOR_DURATION_SCALE,1f)==0f
    var reduced by remember(resolver){mutableStateOf(disabled())}
    DisposableEffect(resolver) {
        val observer=object:ContentObserver(Handler(Looper.getMainLooper())){override fun onChange(selfChange:Boolean){reduced=disabled()}}
        resolver.registerContentObserver(Settings.Global.getUriFor(Settings.Global.ANIMATOR_DURATION_SCALE),false,observer)
        onDispose{resolver.unregisterContentObserver(observer)}
    }
    return reduced
}

@Composable private fun DifficultyBadge(d:Difficulty) {
    val tint=readable(d.color,PaperFace)
    val shape=RoundedCornerShape(50)
    Text(d.label,fontSize=10.sp,lineHeight=12.sp,fontWeight=FontWeight.Bold,color=tint,maxLines=1,modifier=Modifier.background(Brush.verticalGradient(listOf(Color(0xfffff7e2),Color(0xffeed8ad))),shape).border(1.dp,Color(0xffd4a150).copy(alpha=.6f),shape).padding(horizontal=8.dp,vertical=1.dp).semantics{contentDescription="难度：${d.label} ${d.originalLabel}"})
}

@Composable private fun Action(icon:ImageVector,label:String,enabled:Boolean=true,slot:Dp=40.dp,dark:Boolean=false,goldTint:Boolean=false,onClick:()->Unit) {
    val interaction=remember{MutableInteractionSource()};val pressed by interaction.collectIsPressedAsState()
    if(dark){
        val circle=RoundedCornerShape(50)
        Box(Modifier.size(slot).clip(circle).background(Color(0xfffffaec).copy(alpha=if(pressed).22f else .10f),circle).border(1.dp,Color(0xfff6da9e).copy(alpha=.38f),circle).clickable(enabled=enabled,interactionSource=interaction,indication=null,role=Role.Button,onClick=onClick),contentAlignment=Alignment.Center) {
            Icon(icon,contentDescription=label,tint=(if(goldTint)Color(0xfff6ce81) else Color(0xfffff8e6)).copy(alpha=if(enabled)1f else .35f),modifier=Modifier.size(slot*.50f))
        }
    }else{
        Box(Modifier.size(slot).gameControlFace(pressed).clip(RoundedCornerShape(10.dp)).clickable(enabled=enabled,interactionSource=interaction,indication=null,role=Role.Button,onClick=onClick),contentAlignment=Alignment.Center) {
            Icon(icon,contentDescription=label,tint=(if(label=="提示")HintInk else Green).copy(alpha=if(enabled)1f else .3f),modifier=Modifier.size(slot*.53f))
        }
    }
}
/** Labeled dock control: icon over a short word, at least 52dp tall. */
@Composable private fun DockButton(icon:ImageVector,label:String,description:String=label,enabled:Boolean=true,modifier:Modifier=Modifier,onClick:()->Unit) {
    val interaction=remember{MutableInteractionSource()};val pressed by interaction.collectIsPressedAsState()
    val isHint=label=="提示"
    val tint=(if(isHint)Color(0xff5a380a) else Color(0xff1a4636)).copy(alpha=if(enabled)1f else .36f)
    Box(modifier.widthIn(max=76.dp).height(52.dp).gameControlFace(pressed&&enabled,gold=isHint).clip(RoundedCornerShape(10.dp)).clickable(enabled=enabled,interactionSource=interaction,indication=null,role=Role.Button,onClick=onClick).semantics{contentDescription=description;if(!enabled)disabled()},contentAlignment=Alignment.Center) {
        Column(horizontalAlignment=Alignment.CenterHorizontally,modifier=Modifier.padding(bottom=2.dp)) {
            Icon(icon,null,Modifier.size(21.dp),tint=tint)
            Text(label,fontSize=(10f/LocalDensity.current.fontScale.coerceAtLeast(1f)).sp,lineHeight=12.sp,fontWeight=FontWeight.Bold,color=tint,maxLines=1)
        }
    }
}
/** Fixed toolbar under the board: the selected tile's turns and move-back on the left,
 * undo, hint and reset on the right. Nothing here ever covers a board cell. */
/** Obstacles cleared so far and a gold track that follows the horse. The count recomposes
 * only when it changes; the track reads the progress while drawing. */
@Composable private fun RunMeter(s:GameState,modifier:Modifier) {
    val total=remember(s.activeRoute){s.activeRoute.count{it.jump!=null}}
    val crossed by remember(s){derivedStateOf{crossingFeedback(s.rules,s.activeRoute,s.runProgress).crossed}}
    Column(modifier,verticalArrangement=Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)){
            Icon(Icons.Default.EmojiEvents,null,Modifier.size(15.dp),tint=Accent)
            Text("已跨越 $crossed / $total",fontSize=13.sp,fontWeight=FontWeight.Bold,color=Green,maxLines=1)
            Spacer(Modifier.weight(1f))
            Text(if(crossed>=total)"冲向终点！" else "加油，继续跳！",fontSize=11.sp,color=Brown,maxLines=1)
        }
        Canvas(Modifier.fillMaxWidth().height(8.dp)){
            val r=CornerRadius(size.height/2)
            drawRoundRect(Well,cornerRadius=r)
            drawRoundRect(Brush.horizontalGradient(listOf(Color(0xffe2a434),Color(0xffefbc54))),size=Size(size.width*s.runProgress.coerceIn(0f,1f),size.height),cornerRadius=r)
        }
    }
}
@Composable private fun ActionDock(s:GameState,modifier:Modifier) {
    if(s.running){
        // Kept on the left, away from undo, hint and reset, so a repeated hint tap cannot skip the run.
        Row(modifier.oakDock(16.dp).padding(horizontal=7.dp,vertical=5.dp),verticalAlignment=Alignment.CenterVertically){
            Box(Modifier.fillMaxWidth(.40f).height(50.dp).gameControlFace().clip(RoundedCornerShape(10.dp)).clickable(role=Role.Button){s.finishRun()}.semantics{contentDescription="跳过动画"},contentAlignment=Alignment.Center){
                Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(7.dp)){
                    Icon(Icons.Default.SkipNext,null,Modifier.size(22.dp),tint=Green)
                    Text("跳过动画",fontSize=13.sp,fontWeight=FontWeight.Bold,color=Green)
                }
            }
            Spacer(Modifier.width(8.dp))
            RunMeter(s,Modifier.weight(1f).height(50.dp).background(Color(0xfffffbf1).copy(alpha=.88f),RoundedCornerShape(10.dp)).border(1.dp,Color(0xff946b38).copy(alpha=.35f),RoundedCornerShape(10.dp)).padding(horizontal=10.dp,vertical=5.dp))
        }
        return
    }
    val id=s.selected;val placed=id?.let{i->s.placed.firstOrNull{it.id==i}}
    Row(modifier.oakDock(16.dp).padding(horizontal=7.dp,vertical=5.dp).semantics{contentDescription="棋盘操作"},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)) {
        val key=Modifier.weight(1f,fill=false).fillMaxWidth()
        Row(Modifier.weight(3.8f).semantics{contentDescription=if(placed!=null)"拼板操作" else if(id!=null)"托盘拼板操作" else "未选拼板"},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)) {
            if(id!=null){
                val medShape=RoundedCornerShape(10.dp)
                Box(Modifier.size(44.dp,52.dp).background(Brush.verticalGradient(listOf(Color(0xffb88e57),Color(0xff9e7440))),medShape).border(1.dp,Color(0xff886030),medShape),contentAlignment=Alignment.Center){NumberBadge(id,s,30.dp)}
                turnActions(s.turnMode).forEach{action->
                    when(action){
                        -1->DockButton(Icons.Default.RotateLeft,"逆时针","逆时针旋转90度",modifier=key){s.rotatePiece(id,-1)}
                        1->DockButton(Icons.Default.RotateRight,"顺时针","顺时针旋转90度",modifier=key){s.rotatePiece(id,1)}
                        else->if(placed!=null)DockButton(Icons.Default.Unarchive,"移回",modifier=key){s.removePiece(id)}
                    }
                }
            }else Row(Modifier.weight(1f).height(52.dp).background(Color(0xfffffbf1).copy(alpha=.82f),RoundedCornerShape(10.dp)).border(1.dp,Color(0xff946b38).copy(alpha=.36f),RoundedCornerShape(10.dp)).padding(horizontal=12.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)){
                Icon(Icons.Default.TouchApp,null,Modifier.size(18.dp),tint=Color(0xff5d4327))
                Text("点拼板选择 · 再点一次旋转",fontSize=11.sp,lineHeight=14.sp,fontWeight=FontWeight.SemiBold,color=Color(0xff5d4327),maxLines=2)
            }
        }
        Box(Modifier.size(1.dp,34.dp).background(Color(0xff6c481c).copy(alpha=.36f)))
        DockButton(Icons.Default.Undo,"撤销",enabled=s.canUndo,modifier=Modifier.weight(1f).fillMaxWidth()){s.undo()}
        DockButton(Icons.Default.Lightbulb,"提示",modifier=Modifier.weight(1f).fillMaxWidth()){s.hint()}
        DockButton(Icons.Default.Refresh,"重置",modifier=Modifier.weight(1f).fillMaxWidth()){s.showDialog("confirm-reset")}
    }
}
@Composable private fun NumberBadge(id:Int,s:GameState,diameter:Dp=25.dp,active:Boolean=false,description:String?=null,passed:Boolean=false,pulse:Float=0f) {
    val shape=RoundedCornerShape(50)
    Box(Modifier.size(diameter).zIndex(if(active||pulse>.001f)2f else 0f).graphicsLayer{scaleX=1f+pulse*.14f;scaleY=1f+pulse*.14f}.drawBehind{
        val radius=size.minDimension/2
        if(pulse>.001f)drawCircle(Color(0xffefbc54).copy(alpha=.45f*pulse),radius+3.dp.toPx())
        // All progress decoration stays outside the number face; the digit is drawn last.
        if(active||passed)drawCircle(if(passed)Color(0xffd9a442)else Green,radius+1.dp.toPx(),style=Stroke(2.dp.toPx()))
    }.background(Color(numberFace(id)),shape).border(1.dp,Color(0xfff9e8c8),shape).then(if(description!=null)Modifier.semantics{contentDescription=description;stateDescription=if(passed)"已跨越${if(pulse>.01f)"，完成动效中"else""}"else"等待跨越"}else Modifier),contentAlignment=Alignment.Center) {
        Text("$id",color=Color(numberInk(id)),fontSize=(diameter.value*.57f/LocalDensity.current.fontScale.coerceAtLeast(1f)).sp,fontWeight=FontWeight.Bold,maxLines=1)
    }
}
@Composable internal fun CourseSequence(s:GameState,l:Level,modifier:Modifier=Modifier,crossed:Int=0,pulse:Float=0f) {
    BoxWithConstraints(modifier.clubWell(12.dp).padding(horizontal=9.dp,vertical=9.dp).semantics{contentDescription="障碍顺序";stateDescription="${s.startGate.ifEmpty{"?"}} → ${l.sequence.joinToString(" → ")} → ${s.finishGate.ifEmpty{"?"}}"}) {
        val rows=courseRows(l.sequence.size+2,maxWidth.value,LocalDensity.current.fontScale)
        val diameter=min(24f,(maxWidth.value-8f-(rows.maxOf{it.size}-1)*8f)/rows.maxOf{it.size}).dp
        val rowWidth=(diameter.value*rows.maxOf{it.size}+8f*(rows.maxOf{it.size}-1)).dp
        Column(Modifier.fillMaxWidth(),horizontalAlignment=Alignment.CenterHorizontally) {
            rows.forEachIndexed{rowIndex,indices->
                val reversed=rowIndex%2==1
                Row(Modifier.width(rowWidth),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=if(reversed)Arrangement.End else Arrangement.Start) {
                    val display=if(reversed)indices.reversed()else indices
                    display.forEachIndexed{column,index->
                        if(column>0)Icon(if(reversed)Icons.AutoMirrored.Filled.ArrowBack else Icons.AutoMirrored.Filled.ArrowForward,null,Modifier.width(8.dp).height(9.dp),tint=Brown)
                        when(index){
                            0->CourseEndpoint(s.startGate.ifEmpty{"?"},false,diameter)
                            l.sequence.size+1->CourseEndpoint(s.finishGate.ifEmpty{"?"},true,diameter)
                            else->NumberBadge(l.sequence[index-1],s,diameter,s.running&&index-1==crossed,"目标 $index：${l.sequence[index-1]}号",s.running&&index<=crossed,if(s.running&&index==crossed)pulse else 0f)
                        }
                    }
                }
                if(rowIndex<rows.lastIndex)Row(Modifier.width(rowWidth).height(8.dp).padding(horizontal=(diameter.value/2-4).coerceAtLeast(0f).dp),horizontalArrangement=if(reversed)Arrangement.Start else Arrangement.End){Icon(Icons.Default.ArrowDownward,null,Modifier.size(8.dp),tint=Brown)}
            }
        }
    }
}
@Composable private fun CourseEndpoint(letter:String,finish:Boolean,diameter:Dp) {
    val color=if(finish)Color(0xffa95837)else Green
    Box(Modifier.size(diameter).background(Panel,RoundedCornerShape(50)).border(1.5.dp,color,RoundedCornerShape(50)).semantics{contentDescription=if(finish)"目标终点"else"目标起点"},contentAlignment=Alignment.Center) {
        Text(letter,fontSize=(diameter.value*.56f/LocalDensity.current.fontScale.coerceAtLeast(1f)).sp,fontWeight=FontWeight.Bold,color=color,maxLines=1)
    }
}

@Composable fun RacingApp(s:GameState) {
    val drag=remember(s.level.id,s.screen){BoardDrag()}
    val art=gameArt()
    val systemMotion=systemReducedMotion()
    val reducedMotion=s.reduceMotion||systemMotion
    // A solved board starts the run after a short settle; every guard is re-checked then.
    LaunchedEffect(s.level.id,s.placed,s.screen,s.dialog,s.chosenStart,s.chosenFinish,s.foreground,drag.busy) {
        if(s.canAutoRun()&&!drag.busy&&s.trace()!=null){delay(250);if(!drag.busy)s.beginRunIfSolved()}
    }
    // The run follows the session: it halts in the background and resumes after recreation.
    LaunchedEffect(s.running,s.foreground,reducedMotion) {
        if(!s.running||!s.foreground)return@LaunchedEffect
        if(reducedMotion){s.runProgress=1f;s.finishRun();return@LaunchedEffect}
        val duration=s.activeRoute.size.coerceAtLeast(1)*1350f
        // Limit long frame gaps so a slow device still shows each crossing.
        var previous=withFrameMillis{it}
        while(s.running && s.foreground && s.runProgress<1f){
            val now=withFrameMillis{it}
            if(!s.running || !s.foreground)return@LaunchedEffect
            s.runProgress=(s.runProgress+(now-previous).coerceIn(0,100)/duration).coerceAtMost(1f)
            previous=now
        }
        if(!s.foreground)return@LaunchedEffect
        s.finishRun()
    }
    BackHandler(s.screen!="home") { s.home() }
    MaterialTheme(colorScheme=ClubColors,typography=ClubTypography) {
    CompositionLocalProvider(LocalGameArt provides art,LocalReducedMotion provides reducedMotion) {
    Surface(color=Paper,modifier=Modifier.fillMaxSize()) {
        BoxWithConstraints(Modifier.fillMaxSize()) {
        Image(painterResource(R.drawable.arena_backdrop),null,Modifier.fillMaxSize(),contentScale=ContentScale.FillBounds)
        // A cream wash keeps the meadow as atmosphere, so the board and panels lead.
        Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(listOf(Paper.copy(alpha=.80f),Paper.copy(alpha=.66f),Paper.copy(alpha=.80f)))))
        val margin=if(s.screen=="home")12.dp else 14.dp
        val materials=boardMaterials()
        Column(Modifier.safeDrawingPadding().padding(horizontal=margin,vertical=8.dp)) {
            when(s.screen) {
                "home" -> TrainingHome(s)
                "win" -> {GameHeader(s);WinScreen(s)}
                else -> BoxWithConstraints(Modifier.fillMaxSize()) {
                    // Phones keep a compact tray. Tablets (shortest side ≥ 600dp) give the board
                    // the full 5.3-cell height and a wider tray so ten tiles stay tappable.
                    val tablet=min(maxWidth.value,maxHeight.value)>=600f
                    val trayReserve=(if(tablet)380f else 300f)+6f*(s.level.requiredPieces.size-6).coerceAtLeast(0)
                    val boardShare=if(tablet).62f else .54f
                    val dock=64f;val gap=8f
                    // The tilted board is wider than tall, so in 3D it takes all the width the tray spares.
                    val spare=(maxWidth.value-trayReserve).coerceAtLeast(maxWidth.value*boardShare)
                    val boardWidth=spare.dp
                    Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(if(tablet)18.dp else 14.dp),verticalAlignment=Alignment.CenterVertically) {
                        Column(Modifier.width(boardWidth).fillMaxHeight(),verticalArrangement=Arrangement.spacedBy(gap.dp)) {
                            RunBoard(s,Modifier.weight(1f).fillMaxWidth(),drag)
                            ActionDock(s,Modifier.fillMaxWidth().height(dock.dp))
                        }
                        Workbench(s,drag,Modifier.weight(1f).fillMaxHeight().clubPanel())
                    }
                }
            }
        }
        // Root coordinates let a single native gesture travel from tray to board. The finger
        // only moves this layer; the tile is re-recorded when its validity flips.
        // Over the 3D board the scene itself lifts the tile, so this flat copy steps aside.
        val flatLift by remember(drag,s){derivedStateOf{drag.piece?.takeIf{!drag.overBoard}}}
        flatLift?.let{p->
            val invalid by remember(drag,p){derivedStateOf{drag.problem(s).isNotEmpty()}}
            Canvas(Modifier.fillMaxSize().graphicsLayer{val origin=drag.liftOrigin;translationX=origin.x;translationY=origin.y-18.dp.toPx()}) {
                val(w,h)=s.rules.dimensions(p.r);val u=drag.unit
                drawContext.canvas.saveLayer(Rect(Offset.Zero,Size(w*u,h*u)),Paint().apply{alpha=.86f});paintTile(s.rules,p.copy(x=0,y=0),u,Offset.Zero,materials,selected=true,number=true);if(invalid)drawRoundRect(Color(0xffc04835),Offset.Zero,Size(w*u,h*u),CornerRadius(u*.06f),style=Stroke(2.dp.toPx()));drawContext.canvas.restore()
            }
        }
        }
    }
    if(s.dialog.isNotEmpty()) ClubDialog(s)
    }
    }
}

@Composable private fun TrainingHome(s:GameState) {
    val fontScale=LocalDensity.current.fontScale
    val difficulty=s.rules.difficulties.first{it.id==s.selectedDifficultyId}
    val levels=s.rules.levels.filter{it.difficultyId==difficulty.id}
    val solved=s.rules.levels.count{s.solved(it.id)};val solvedHere=levels.count{s.solved(it.id)}
    val hue=nativeColor(difficulty.color)
    Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(12.dp)) {
        HomeHero(s,Modifier.weight(.31f).fillMaxHeight())
        Column(Modifier.weight(.69f).fillMaxHeight().clubPanel(20.dp).padding(horizontal=11.dp,vertical=8.dp),verticalArrangement=Arrangement.spacedBy(5.dp)) {
        Row(Modifier.fillMaxWidth().height(36.dp),verticalAlignment=Alignment.CenterVertically) {
            Text("选择关卡",fontSize=18.sp,fontFamily=FontFamily.Serif,color=Green,fontWeight=FontWeight.Bold,maxLines=1)
            Box(Modifier.weight(1f).height(8.dp).padding(horizontal=8.dp).drawBehind {
                val cy=size.height/2;val d=3.dp.toPx()
                val diamond=Path().apply{moveTo(0f,cy);lineTo(d,cy-d);lineTo(d*2,cy);lineTo(d,cy+d);close()}
                drawPath(diamond,Color(0xffc89643))
                if(size.width>d*2+2f)drawLine(Brush.horizontalGradient(listOf(Color(0xffd3b686),Color(0xffd3b686).copy(alpha=.16f))),Offset(d*2+2f,cy),Offset(size.width,cy),strokeWidth=1.dp.toPx())
            })
            val pill=RoundedCornerShape(50)
            Row(Modifier.height(32.dp).background(Brush.verticalGradient(listOf(Color(0xfffffdf8),Color(0xfff3e6cd))),pill).border(1.dp,Color(0xffd5bc92),pill).padding(horizontal=12.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(7.dp)) {
                Icon(Icons.Default.EmojiEvents,null,Modifier.size(15.dp),tint=Color(0xffc2882c))
                Text("$solved / 80 已完成",fontSize=if(fontScale>1.15f)11.sp else 12.sp,maxLines=1,color=Green,fontWeight=FontWeight.Bold)
                ProgressTrack(solved/80f,Green,Modifier.width(48.dp))
            }
            Spacer(Modifier.width(6.dp));Action(Icons.Default.HelpOutline,"玩法",slot=35.dp){s.showDialog("help")}
            Spacer(Modifier.width(5.dp));Action(Icons.Default.Settings,"设置",slot=35.dp){s.showDialog("settings")}
        }
                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)) {
                    s.rules.difficulties.forEachIndexed{index,d->
                        DifficultyPlaque(d,index,d.id==s.selectedDifficultyId,Modifier.weight(1f)){s.selectedDifficultyId=d.id}
                    }
                }
                val progShape=RoundedCornerShape(50)
                Row(Modifier.fillMaxWidth().background(Color(0xfff3e7d1),progShape).border(1.dp,Color(0xffe1cea8),progShape).padding(horizontal=10.dp,vertical=3.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(9.dp)) {
                    Text("${difficulty.label}进度",fontSize=11.5.sp,fontWeight=FontWeight.Bold,color=readable(difficulty.color,PlaqueFaceLight),maxLines=1)
                    if(fontScale<=1.15f){
                        Row(Modifier.weight(1f),horizontalArrangement=Arrangement.spacedBy(3.dp)) {
                            levels.forEach{lvl->
                                val filled=s.solved(lvl.id)
                                Box(Modifier.weight(1f).height(5.5.dp).clip(progShape).background(if(filled)Brush.horizontalGradient(listOf(hue,Color(0xffe5b55c)))else Brush.horizontalGradient(listOf(Color(0xffe2d3b7),Color(0xffe2d3b7)))))
                            }
                        }
                    }else{
                        ProgressTrack(solvedHere/levels.size.coerceAtLeast(1).toFloat(),hue,Modifier.weight(1f))
                    }
                    Text("$solvedHere / ${levels.size}",fontSize=11.sp,fontWeight=FontWeight.Bold,color=readable(difficulty.color,PlaqueFaceLight),maxLines=1)
                }
                BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
                    val cardHeight=maxOf((42f+max(0f,fontScale-1f)*32f).dp,(maxHeight-15.dp)/4)
                    LazyVerticalGrid(columns=GridCells.Fixed(4),modifier=Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(6.dp),verticalArrangement=Arrangement.spacedBy(5.dp)) {
                        items(levels,key={it.id}){l->
                            ChallengePlaque(s,l,difficulty,cardHeight,Modifier.fillMaxWidth())
                        }
                    }
                }
        }
    }
}
/** Clubhouse hero poster card with double-gold keyline and embossed brass CTA plaque. */
@Composable private fun HomeHero(s:GameState,modifier:Modifier) {
    val next=s.recommendedLevel()
    val heroShape=RoundedCornerShape(20.dp)
    Box(modifier.shadow(6.dp,heroShape).clip(heroShape).border(1.5.dp,Color(0xff1b4737),heroShape)) {
        Image(painterResource(R.drawable.horse_arena),null,Modifier.fillMaxSize(),contentScale=ContentScale.Crop)
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color(0xff13352f).copy(alpha=.76f),.42f to Color.Transparent,1f to Color(0xff0f2d26).copy(alpha=.95f))).drawBehind {
            val inset=5.5.dp.toPx();val r=(20.dp.toPx()-inset).coerceAtLeast(4f)
            if(size.width>inset*2 && size.height>inset*2){
                drawRoundRect(Color(0xfff4d28a).copy(alpha=.48f),Offset(inset,inset),Size(size.width-inset*2,size.height-inset*2),CornerRadius(r),style=Stroke(1.dp.toPx()))
            }
        })
        Column(Modifier.fillMaxSize().padding(15.dp)) {
            Text("♞ RacingClub",fontSize=19.sp,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,color=Color(0xfffff8e3),maxLines=1)
            Text("EQUESTRIAN ROUTE PUZZLE",fontSize=8.5.sp,letterSpacing=1.4.sp,fontWeight=FontWeight.Bold,color=Color(0xfff2cf88),maxLines=1)
            Spacer(Modifier.weight(1f))
            Text("马术训练场",fontSize=23.sp,lineHeight=27.sp,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,color=Color(0xfffff8e3),maxLines=1)
            Text("转动拼板，连通道路，跃过障碍",fontSize=11.sp,lineHeight=15.sp,color=Color(0xfffff6e2).copy(alpha=.9f),maxLines=1,overflow=TextOverflow.Ellipsis)
            Spacer(Modifier.height(10.dp))
            val btnShape=RoundedCornerShape(12.dp)
            val actionWord=if(s.inProgress(next.id))"继续挑战" else if(s.solved(next.id))"再次挑战" else "开始挑战"
            Row(Modifier.fillMaxWidth().height(44.dp).shadow(3.dp,btnShape).clip(btnShape).background(Brush.verticalGradient(listOf(Color(0xffffe5a1),Color(0xfff0bb5c),Color(0xffe0a33f))),btnShape).border(1.dp,Color(0xffffecb9),btnShape).clickable(role=Role.Button){s.start(next)}.semantics(mergeDescendants=true){contentDescription="继续挑战 ${next.number}"}.padding(horizontal=12.dp),verticalAlignment=Alignment.CenterVertically) {
                Icon(Icons.Default.PlayArrow,null,Modifier.size(17.dp),tint=Color(0xff2d2210))
                Spacer(Modifier.width(4.dp))
                Text(actionWord,fontSize=13.5.sp,fontWeight=FontWeight.Bold,color=Color(0xff2d2210),maxLines=1)
                Spacer(Modifier.weight(1f))
                Box(Modifier.size(1.dp,15.dp).background(Color(0xff6e4a1a).copy(alpha=.35f)))
                Spacer(Modifier.width(8.dp))
                Text("第 ${next.number} 关",fontSize=12.5.sp,fontWeight=FontWeight.Bold,color=Color(0xff2d2210),maxLines=1)
            }
        }
    }
}

/** Owns the 100 ms clock tick, so the timer refresh recomposes only this text. */
@Composable private fun ClockText(s:GameState) {
    var tick by remember { mutableLongStateOf(0) }
    LaunchedEffect(s.running,s.foreground,s.dialog) { while(!s.running && s.foreground && s.dialog.isEmpty()) { tick++;delay(100) } }
    Text(clock(if(s.running||s.screen=="win")s.elapsed else s.time()+tick*0),fontSize=12.5.sp,fontWeight=FontWeight.Bold,fontFamily=FontFamily.Monospace,color=Color(0xff1b4636),maxLines=1)
}
/** One compact bar: back, the level and its chapter, then ranking, settings and help. */
@Composable private fun GameHeader(s:GameState,modifier:Modifier=Modifier,dark:Boolean=false) {
    Row(modifier.fillMaxWidth().heightIn(min=42.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)) {
        Action(Icons.AutoMirrored.Filled.ArrowBack,"返回",slot=36.dp,dark=dark){s.home()}
        Spacer(Modifier.width(2.dp))
        Row(Modifier.weight(1f),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(7.dp)) {
            Text("挑战 ${s.level.number}",fontSize=17.sp,lineHeight=19.sp,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,color=if(dark)Color(0xfffffae9) else Green,maxLines=1)
            DifficultyBadge(s.difficulty())
        }
        Action(Icons.Default.EmojiEvents,"本关排行榜",enabled=!s.running,slot=36.dp,dark=dark,goldTint=true){s.showDialog("rank")}
        Action(Icons.Default.Settings,"设置",enabled=!s.running,slot=36.dp,dark=dark){s.showDialog("settings")}
        Action(Icons.Default.HelpOutline,"玩法",enabled=!s.running,slot=36.dp,dark=dark){s.showDialog("help")}
    }
}
/** Ivory-and-brass chronometer capsule over the board's top-left corner. */
@Composable private fun ClockChip(s:GameState,modifier:Modifier=Modifier) {
    val pill=RoundedCornerShape(50)
    Row(modifier.height(31.dp).shadow(2.dp,pill).background(Brush.verticalGradient(listOf(Color(0xfffffef9),Color(0xfff5e9d2))),pill).border(1.2.dp,Color(0xffd1b68a),pill).padding(horizontal=11.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)){
        Icon(Icons.Default.Timer,null,Modifier.size(15.dp),tint=Color(0xffb98229))
        ClockText(s)
        Box(Modifier.size(1.dp,12.dp).background(Color(0xffd7c09a)))
        Text("${s.moves} 步",fontSize=11.sp,fontWeight=FontWeight.Bold,color=Color(0xff6e5235),maxLines=1)
    }
}

/** The animation overlay reads the clock independently of the static board. */
@Composable private fun RunBoard(s:GameState,modifier:Modifier,drag:BoardDrag) {
    Box(modifier.drawBehind {
        val rx=size.width*.47f;val ry=size.height*.43f;val center=Offset(size.width*.5f,size.height*.55f)
        if(rx>10f && ry>10f){
            drawOval(Brush.radialGradient(listOf(Color(0xffddc294).copy(alpha=.46f),Color(0xffe9d5b1).copy(alpha=.22f),Color.Transparent),center=center,radius=max(rx,ry)),Offset(center.x-rx,center.y-ry),Size(rx*2,ry*2))
        }
    }) {
        NativeBoard3D(s,Modifier.fillMaxSize(),drag,topInset=38.dp)
        ClockChip(s,Modifier.align(Alignment.TopStart).padding(start=4.dp,top=2.dp))
    }
}
@Composable private fun RouteProgress(s:GameState,modifier:Modifier) {
    val crossing by remember(s){derivedStateOf{crossingFeedback(s.rules,s.activeRoute,s.runProgress)}}
    CourseSequence(s,s.level,modifier,crossing.crossed,crossing.pulse)
}

@Composable private fun Workbench(s:GameState,drag:BoardDrag,modifier:Modifier) {
    val materials=boardMaterials()
    val reducedMotion=LocalReducedMotion.current
    BoxWithConstraints(modifier.clip(RoundedCornerShape(18.dp))) {
    Column(Modifier.fillMaxSize()) {
        GameHeader(s,Modifier.background(Brush.horizontalGradient(listOf(Color(0xff214f3d),Color(0xff133629)))).drawBehind {
            val bar=2.5.dp.toPx()
            drawRect(Color(0xffd4a150),Offset(0f,size.height-bar),Size(size.width,bar))
        }.padding(start=8.dp,end=8.dp,top=5.dp,bottom=7.dp),dark=true)
        Column(Modifier.weight(1f).fillMaxWidth().padding(horizontal=9.dp,vertical=4.dp)) {
        SectionLabel("路线顺序"){
            EndpointLabel(false,s.startGate,if(s.level.solveEndpoints&&!s.running)({s.showDialog("start")})else null)
            EndpointLabel(true,s.finishGate,if(s.level.solveEndpoints&&!s.running)({s.showDialog("finish")})else null)
        }
        RouteProgress(s,Modifier.fillMaxWidth().padding(top=2.dp))
        val needed=s.level.requiredPieces
        SectionLabel("本关拼板",Modifier.padding(top=3.dp,bottom=2.dp),note="放置 ${needed.count{id->s.placed.any{it.id==id}}} / ${needed.size}")
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
            // Tiles are two cells long and wait lying flat, so pick the column count that gives a
            // 2:1 tile its largest cell size; cards never grow taller than such a tile needs.
            val pieces=s.level.requiredPieces;val gap=6f;val inset=8f
            fun unitFor(c:Int):Float{val rowsFor=(pieces.size+c-1)/c;return min(((maxWidth.value-gap*(c-1))/c-inset)/2f,(maxHeight.value-gap*(rowsFor-1))/rowsFor-inset)}
            val minCols=if(pieces.size>=2 && maxWidth.value>=220f)2 else 1
            val choices=minCols..min(4,pieces.size.coerceAtLeast(1))
            val fits=choices.filter{c->val n=(pieces.size+c-1)/c;maxHeight.value>=44*n+gap*(n-1)}
            val columns=(fits.ifEmpty{(1..min(4,pieces.size.coerceAtLeast(1))).toList()}).maxBy{c->unitFor(c)-c*.01f}
            val rows=pieces.chunked(columns)
            val cardWidth=(maxWidth.value-gap*(columns-1))/columns
            val cardHeight=min(cardWidth*.62f,(maxHeight.value-gap*(rows.size-1))/rows.size).coerceAtLeast(44f).dp
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(gap.dp)) {
                rows.forEach { row ->
                    Row(horizontalArrangement=Arrangement.spacedBy(gap.dp)) {
                        row.forEach { id ->
                            val active=s.selected==id
                            val placed=s.placed.firstOrNull{it.id==id};val covered=placed?.let{s.rules.coveredBy(it,s.placed).isNotEmpty()}==true
                            val turn=placed?.r?:if(active)s.rotation else 0
                            var origin by remember{id.let{mutableStateOf(Offset.Zero)}}
                            val slotShape=RoundedCornerShape(11.dp)
                            val slotFill=when{
                                active->listOf(Color(0xffe3ede0),Color(0xffeef4ea))
                                placed!=null->listOf(Color(0xffe7d9bc),Color(0xffefe4cd))
                                else->listOf(Color(0xffede0c5),Color(0xfff7efe0))
                            }
                            Box(Modifier.weight(1f).height(cardHeight).onGloballyPositioned{origin=it.positionInRoot()}.background(Brush.verticalGradient(slotFill),slotShape).then(if(active)Modifier.border(3.dp,Accent.copy(alpha=.45f),slotShape).border(1.6.dp,Green,slotShape) else Modifier.border(1.2.dp,if(covered)Color(0xffa96b1e).copy(alpha=.65f) else if(placed!=null)Color(0xffcbb187) else Color(0xffd5be97),slotShape)).pointerInput(id,s.running){
                                awaitEachGesture{
                                    val down=awaitFirstDown(requireUnconsumed=false);if(s.running)return@awaitEachGesture
                                    // Another finger already owns a tile: this press changes nothing.
                                    val token=Any();if(!drag.claim(token))return@awaitEachGesture
                                    val wasSelected=s.pressTile(id)
                                    val p=s.rackPiece(id)
                                    val slop=max(viewConfiguration.touchSlop,12.dp.toPx());var moving=false
                                    try{while(true){
                                        val change=awaitPointerEvent().changes.firstOrNull{it.id==down.id}?:break
                                        if(change.isConsumed)break
                                        if(!moving&&(change.position-down.position).getDistance()>slop)moving=drag.begin(s,token,p,origin+down.position)
                                        if(moving){drag.moveTo(token,origin+change.position);change.consume()}
                                        if(!change.pressed){if(moving)drag.finish(s,token)else s.releaseRackTap(id,wasSelected);break}
                                    }}finally{drag.release(token)}
                                }
                            }.clearAndSetSemantics {
                                role=Role.Button
                                if(s.running)disabled()
                                onClick(if(active)"旋转" else "选中"){if(s.running)false else{s.tapTile(id);true}}
                                contentDescription="拼板 $id"
                                selected=active
                                // Keep the visible status discoverable on this one actionable node.
                                if(placed!=null)text=AnnotatedString(if(covered)"被遮挡"else"已放置")
                                stateDescription="${if(active)"已选中"else"未选中"}，${if(placed!=null)"已放置"else"待放置"}，${turn*90}度${if(covered)"，下层被遮挡，点按置顶"else""}"
                            }.padding(3.dp),contentAlignment=Alignment.Center) {
                                // The card shows the tile exactly as it will land, and swings into each new turn.
                                var spin by remember{mutableFloatStateOf(0f)};var shownTurn by remember{mutableIntStateOf(turn)}
                                if(shownTurn!=turn){val d=((turn-shownTurn)%4+4)%4;spin+=if(d==3)-90f else d*90f;shownTurn=turn}
                                val swing by animateFloatAsState(spin,tween(if(reducedMotion)0 else 220,easing=FastOutSlowInEasing),label="tray-turn")
                                Canvas(Modifier.fillMaxSize().padding(1.dp).graphicsLayer{rotationZ=swing-spin;alpha=if(placed!=null).55f else 1f}){
                                    val r=turn;val(w,h)=s.rules.dimensions(r);val u=min(size.width/w,size.height/h)
                                    val origin=Offset((size.width-w*u)/2,(size.height-h*u)/2)
                                    val numberBounds=if(u>0f)Rect(-origin.x/u+.04f,-origin.y/u+.04f,(size.width-origin.x)/u-.04f,(size.height-origin.y)/u-.04f)else null
                                    paintTile(s.rules,Placement(id,0,0,r),u,origin,materials,selected=active,number=true,minimumNumberFont=11.dp.toPx(),numberBounds=numberBounds)
                                }
                                if(placed!=null){
                                    val tagShape=RoundedCornerShape(50)
                                    val tagBg=if(covered)Color(CoveredTag)else Color(0xff21523e)
                                    Row(Modifier.align(Alignment.TopEnd).padding(2.dp).background(tagBg,tagShape).border(.8.dp,Color(0xffffecbc).copy(alpha=.55f),tagShape).padding(horizontal=if(cardWidth>=132f)6.dp else 4.dp,vertical=2.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(2.dp)){
                                        Icon(if(covered)Icons.Default.Layers else Icons.Default.Check,null,Modifier.size(10.dp),tint=Color(0xfffff8e4))
                                        if(cardWidth>=132f)Text(if(covered)"被遮挡"else"已放置",fontSize=9.sp,lineHeight=10.sp,fontWeight=FontWeight.Bold,color=Color(0xfffff8e4),maxLines=1)
                                    }
                                }
                            }
                        }
                        if(rows.size>1)repeat(columns-row.size){Spacer(Modifier.weight(1f))}
                    }
                }
            }
        }
        PlacementFeedback(s,drag)
        }
    }
    }
}

/** Isolated so a moving finger recomposes this line only, and only when its text changes. */
@Composable private fun PlacementFeedback(s:GameState,drag:BoardDrag) {
    val message by remember(s,drag){derivedStateOf{
        val error=if(drag.piece!=null)drag.problem(s)else s.message
        val coveredCount=s.placed.count{s.rules.coveredBy(it,s.placed).isNotEmpty()}
        val feedback=when {
            drag.piece!=null -> drag.feedback(s)
            error.isNotEmpty() -> error
            coveredCount>0 -> "$coveredCount 块被遮挡 · 点右侧编号置顶"
            s.running -> "路线已连通，马儿出发了！"
            s.placed.size==s.level.requiredPieces.size -> {
                val routes=if(s.level.solveEndpoints)s.endpointRoutes()else emptyList()
                when{
                    routes.size>1 -> "有多组可行的起终点，请点入口字母选择"
                    routes.size==1 || !s.level.solveEndpoints && s.trace()!=null -> "路线已连通！"
                    s.level.solveEndpoints && s.rules.trace(s.level,s.placed)!=null -> "起终点与路线不符，点木牌重新选择"
                    else -> "请检查道路连接和跨栏顺序"
                }
            }
            else -> ""
        }
        error to feedback
    }}
    val(error,feedback)=message
    // Persistent amber feedback survives the gesture until every overlap is resolved.
    val isErr=error.isNotEmpty()
    val fbShape=RoundedCornerShape(9.dp)
    Box(Modifier.fillMaxWidth().height(28.dp).then(if(feedback.isNotEmpty())Modifier.background(Brush.verticalGradient(if(isErr)listOf(Color(0xfffdf1ed),Color(0xfff9e3dc))else listOf(Color(0xfff5ecd8),Color(0xffeee1c5))),fbShape).border(1.dp,if(isErr)Color(0xffdfa595)else Color(0xffdec9a3),fbShape).padding(horizontal=8.dp)else Modifier),contentAlignment=Alignment.CenterStart){
        if(feedback.isNotEmpty())Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)){
            Icon(if(feedback.contains("遮挡")||feedback.contains("叠放"))Icons.Default.Layers else Icons.Default.Info,null,Modifier.size(13.dp),tint=if(isErr)Color(0xffa9442b)else Color(0xff9c6b24))
            Text(feedback,fontSize=10.sp,lineHeight=12.sp,fontWeight=if(isErr)FontWeight.Bold else FontWeight.Medium,color=if(isErr)Color(0xffa9442b)else Color(0xff674c31),maxLines=2,modifier=Modifier.semantics{contentDescription="放置提示";stateDescription=feedback})
        }
    }
}

/** Result page: a show rosette over the arena photo, stars for how it was solved, the time
 * with its place on the local board, and the next steps. Confetti falls once on arrival. */
@Composable private fun WinScreen(s:GameState) {
    val reducedMotion=LocalReducedMotion.current
    val records=remember(s.level.id,s.elapsed){s.repository.list(s.level.id)}
    val place=records.indexOfFirst{it.millis==s.elapsed&&it.moves==s.moves}+1
    val stars=when{s.hints==0->3;s.hints*2<=s.level.requiredPieces.size->2;else->1}
    val next=s.rules.levels.firstOrNull{it.id>s.level.id}
    val show=remember(s.level.id){Animatable(0f)}
    LaunchedEffect(s.level.id,reducedMotion){show.animateTo(1f,tween(if(reducedMotion)0 else 2600,easing=LinearEasing))}
    Box(Modifier.fillMaxSize().padding(top=10.dp)) {
    Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(16.dp)) {
        Box(Modifier.weight(.9f).fillMaxHeight().shadow(5.dp,RoundedCornerShape(18.dp)).clip(RoundedCornerShape(18.dp)),contentAlignment=Alignment.Center) {
            Image(painterResource(R.drawable.horse_arena),null,Modifier.fillMaxSize(),contentScale=ContentScale.Crop)
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Green.copy(alpha=.30f),Green.copy(alpha=.62f),Green.copy(alpha=.92f)))))
            BoxWithConstraints(Modifier.fillMaxSize(),contentAlignment=Alignment.Center) {
            val rosetteSize=minOf(150.dp,maxHeight*.62f,maxWidth*.7f)
            Column(horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(4.dp)) {
                Box(Modifier.size(rosetteSize).graphicsLayer{val k=(show.value*2600f/420f).coerceIn(0f,1f);val pop=1f+.12f*sin(PI.toFloat()*k);scaleX=k*pop;scaleY=k*pop;rotationZ=(1f-k)*-14f},contentAlignment=Alignment.Center) {
                    Canvas(Modifier.fillMaxSize()){paintRosette()}
                    Column(Modifier.offset(y=(-14).dp),horizontalAlignment=Alignment.CenterHorizontally) {
                        Text("挑战",fontSize=11.sp,lineHeight=13.sp,color=Color(0xfffff3d6),fontWeight=FontWeight.Bold)
                        Text(s.level.number,fontSize=34.sp,lineHeight=36.sp,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,color=Color.White)
                    }
                }
                Text("${s.difficulty().label} · 顺利完赛",fontSize=14.sp,fontWeight=FontWeight.Bold,color=Color.White)
            }
            }
        }
        Box(Modifier.weight(1f).fillMaxHeight().clubPanel(),contentAlignment=Alignment.Center){
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=16.dp,vertical=8.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(4.dp)) {
            Text("漂亮，顺利通关！",fontSize=22.sp,fontWeight=FontWeight.Bold,color=Green)
            Row(horizontalArrangement=Arrangement.spacedBy(6.dp),modifier=Modifier.semantics(mergeDescendants=true){contentDescription="$stars 星"}) {
                repeat(3){k->
                    val earned=k<stars
                    Icon(if(earned)Icons.Default.Star else Icons.Default.StarBorder,null,Modifier.size(27.dp).graphicsLayer{
                        val t=((show.value*2600f-380f-k*170f)/240f).coerceIn(0f,1f);val pop=if(earned)1f+.35f*sin(PI.toFloat()*t)else 1f
                        scaleX=t*pop;scaleY=t*pop
                    },tint=if(earned)Accent else Line)
                }
            }
            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)) {
                Text(clock(s.elapsed),fontSize=25.sp,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,color=Brown)
                val tag=when{place==1&&records.size>1->"新纪录";records.size<=1->"首次通关";place>0->"第 $place 名";else->null}
                if(tag!=null)Text(tag,fontSize=11.sp,fontWeight=FontWeight.Bold,color=Color.White,maxLines=1,modifier=Modifier.background(if(place==1)Accent else Green,RoundedCornerShape(50)).padding(horizontal=9.dp,vertical=3.dp))
            }
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)) {
                ResultStat("步数","${s.moves}",Modifier.weight(1f))
                ResultStat("提示",if(s.hints==0)"独立完成" else "${s.hints} 次",Modifier.weight(1f))
                ResultStat("本关最佳",records.firstOrNull()?.let{clock(it.millis)}?:clock(s.elapsed),Modifier.weight(1f))
            }
            Spacer(Modifier.height(2.dp))
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)) {
                OutlinedButton(onClick={s.start(s.level)},shape=RoundedCornerShape(12.dp),border=androidx.compose.foundation.BorderStroke(1.dp,Green),contentPadding=PaddingValues(horizontal=12.dp,vertical=10.dp),modifier=Modifier.weight(.8f)) {
                    Icon(Icons.Default.Refresh,null,Modifier.size(17.dp),tint=Green);Spacer(Modifier.width(6.dp));Text("再来一次",fontWeight=FontWeight.Bold,color=Green,maxLines=1)
                }
                Button(onClick={next?.let{s.start(it)}?:s.home()},colors=ButtonDefaults.buttonColors(containerColor=Accent,contentColor=Color(0xff2e281b)),shape=RoundedCornerShape(12.dp),contentPadding=PaddingValues(horizontal=12.dp,vertical=10.dp),modifier=Modifier.weight(1.2f)) {
                    Text(if(next!=null)"挑战下一关" else "返回训练场",fontWeight=FontWeight.Bold,maxLines=1);Spacer(Modifier.width(8.dp));Icon(Icons.AutoMirrored.Filled.ArrowForward,null,Modifier.size(17.dp))
                }
            }
            TextButton(onClick={s.showDialog("rank")}) {Icon(Icons.Default.EmojiEvents,null,Modifier.size(16.dp),tint=Accent);Spacer(Modifier.width(6.dp));Text("查看本关排行榜")}
        }
        }
    }
    if(!reducedMotion)Canvas(Modifier.fillMaxSize()){paintConfetti(show.value)}
    }
}
@Composable private fun ResultStat(label:String,value:String,modifier:Modifier) {
    Column(modifier.clubWell(12.dp).padding(vertical=8.dp,horizontal=6.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(2.dp)) {
        Text(label,fontSize=10.sp,lineHeight=12.sp,color=Brown,maxLines=1)
        Text(value,fontSize=13.sp,lineHeight=16.sp,fontWeight=FontWeight.Bold,color=Green,maxLines=1)
    }
}
/** Horse-show rosette: two notched ribbon tails, a pleated gold ring and a green center. */
private fun DrawScope.paintRosette() {
    val c=Offset(size.width/2,size.height*.42f);val r=size.minDimension*.34f
    fun tail(dx:Float,color:Color) {
        val top=c+Offset(dx*.25f*r,0f);val w=r*.42f;val bottom=c+Offset(dx*r*.55f,r*1.6f)
        val path=androidx.compose.ui.graphics.Path().apply{
            moveTo(top.x-w/2,top.y);lineTo(top.x+w/2,top.y);lineTo(bottom.x+w/2,bottom.y);lineTo(bottom.x,bottom.y-w*.45f);lineTo(bottom.x-w/2,bottom.y);close()
        }
        drawPath(path,color)
    }
    tail(-1f,Color(0xff2f6b45));tail(1f,Color(0xff24583a))
    repeat(22){i->val a=i*2*PI.toFloat()/22;drawCircle(Color(0xffd29a3c),r*.2f,c+Offset(cos(a),sin(a))*r*.98f)}
    drawCircle(Color(0xffefbc54),r*1.02f,c)
    drawCircle(Color(0xfff6d48a),r*.86f,c,style=Stroke(r*.05f))
    drawCircle(Green,r*.74f,c)
    drawCircle(Color(0xffefbc54),r*.66f,c,style=Stroke(r*.025f))
}
/** One shower of confetti over the result: deterministic pieces falling while [t] goes 0→1. */
private fun DrawScope.paintConfetti(t:Float) {
    if(t<=0f||t>=1f)return
    val colors=listOf(Color(0xffefbc54),Color(0xff2f6b45),Color(0xffc04835),Color(0xff3c74a8),Color(0xffa4c45a),Color(0xffb44c86))
    val random=java.util.Random(7)
    repeat(70){i->
        val x=random.nextFloat()*size.width;val delay=random.nextFloat()*.35f;val speed=.75f+random.nextFloat()*.6f
        val k=((t-delay)/(1f-delay)).coerceIn(0f,1f);if(k<=0f)return@repeat
        val y=-20f+k*speed*size.height*1.1f;val sway=sin(k*9f+i)*22f
        val alpha=(1f-((k-.75f)/.25f).coerceIn(0f,1f))
        val w=6f+random.nextFloat()*7f;val h=w*(.4f+.4f*abs(sin(k*12f+i)))
        drawRect(colors[i%colors.size].copy(alpha=alpha),Offset(x+sway-w/2,y-h/2),Size(w,h))
    }
}

@Composable private fun ClubDialog(s:GameState) {
    AlertDialog(onDismissRequest={s.closeDialog()},containerColor=Panel,shape=RoundedCornerShape(20.dp),
        title={Text(when(s.dialog){"rank"->"挑战 ${s.level.number} · 本机排行榜";"start"->"选择起点";"finish"->"选择终点";"settings"->"设置";"tutorial"->"入门引导 ${s.tutorialStep+1} / 4";"confirm-clear"->"清除所有进度？";"confirm-reset"->"重置本关？";else->if(s.dialog.startsWith("gate:"))"入口 ${s.dialog.substringAfter(":")}"else"一条路，刚刚好的顺序"},fontSize=20.sp,lineHeight=27.sp,color=Green,fontWeight=FontWeight.Bold)},
        text={Column(Modifier.verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(10.dp)) {
            when(s.dialog) {
                "rank" -> {
                    val records=s.repository.list(s.level.id)
                    if(records.isEmpty())Text("还没有成绩，完成一次训练就会记录。")
                    records.forEachIndexed { i,r -> Row(Modifier.fillMaxWidth().padding(vertical=3.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)) {
                        Text("${i+1}",modifier=Modifier.width(16.dp),fontSize=13.sp,color=Brown)
                        Text(clock(r.millis),modifier=Modifier.weight(1f),fontSize=14.sp,fontFamily=FontFamily.Monospace,color=Green)
                        Text("${r.moves} 步",fontSize=11.sp,color=Brown)
                        Text(if(r.hints==0)"独立完成" else "使用提示",fontSize=10.sp,color=if(r.hints==0)Green else Brown,modifier=Modifier.background(Color(0xffeee5d4),RoundedCornerShape(50)).padding(horizontal=7.dp,vertical=4.dp))
                    } }
                    Text("成绩保存在本机；线上榜接口已预留。",fontSize=10.sp,lineHeight=15.sp,modifier=Modifier.padding(top=5.dp))
                }
                "settings" -> SettingsBody(s)
                "tutorial" -> Text(listOf("选择右侧的拼板，编号和颜色可以帮助你识别。","在托盘中再次点选拼板，或使用下方旋转按钮，调整方向。","点棋盘格或拖动拼板放置；放错可以移回或撤销。","按右侧的路线顺序连接起点、障碍和终点。准备好就开始吧！")[s.tutorialStep],fontSize=15.sp,lineHeight=23.sp,color=Brown)
                "help" -> {Text("点拼板选中，再点旋转。可以先在托盘转好，再点空格或拖入棋盘。叠放时点托盘编号置顶，消除重叠后才能通关。\n\n岔路要平顺转弯。7 号的两条路互不相通，无障碍支路不计跨栏。同一障碍可以多次跨越。\n\n第 65–80 关会自动识别唯一的起终点。如果有多组可选，点入口木牌或起终点按钮指定，两端可以相同。",fontSize=13.sp,lineHeight=21.sp);TextButton(onClick={s.showTutorial()}){Text("重看分步引导")}}
                "confirm-clear" -> Text("会清除全部分关进度、未完成的摆放和完成标记。本机最佳成绩会保留。此操作不能撤销。",fontSize=13.sp,lineHeight=21.sp,color=Brown)
                "confirm-reset" -> Text("清空本关已摆放的拼板和起终点，重新开始这一关。本机最佳成绩会保留，也可以用撤销恢复。",fontSize=13.sp,lineHeight=21.sp,color=Brown)
                "start", "finish" -> {
                    Text("按字母选择棋盘边界，可与另一端相同。",fontSize=12.sp,color=Brown)
                    Row(horizontalArrangement=Arrangement.spacedBy(8.dp)){s.rules.gates.keys.forEach{letter->OutlinedButton(onClick={s.chooseEndpoint(letter)},modifier=Modifier.size(42.dp),contentPadding=PaddingValues(0.dp)){Text(letter)}}}
                }
                else -> if(s.dialog.startsWith("gate:")){
                    val letter=s.dialog.substringAfter(":")
                    Text("将 $letter 设为起点或终点；两端可以使用同一入口。",fontSize=12.sp,color=Brown)
                    Row(horizontalArrangement=Arrangement.spacedBy(10.dp)){Button(onClick={s.chooseEndpoint(letter,false)}){Text("设为起点")};OutlinedButton(onClick={s.chooseEndpoint(letter,true)}){Text("设为终点")}}
                }
            }
        }},confirmButton={
            if(s.dialog=="confirm-clear") TextButton(onClick={s.clearAllProgress();s.closeDialog()}){Text("清除",color=Danger)}
            else if(s.dialog=="confirm-reset") TextButton(onClick={s.reset();s.closeDialog()},Modifier.semantics{contentDescription="确认重置"}){Text("重置",color=Danger)}
            else if(s.dialog=="tutorial")TextButton(onClick={s.nextTutorial()}){Text(if(s.tutorialStep==3)"开始" else "下一步")}
            else TextButton(onClick={s.closeDialog()}) {Text(if(s.dialog=="settings")"完成" else "知道了")}
        },dismissButton={
            if(s.dialog=="settings") TextButton(onClick={s.showDialog("confirm-clear")},Modifier.semantics{contentDescription="清除所有进度"}){Text("清除所有进度",color=Danger)}
            else if(s.dialog=="confirm-clear") TextButton(onClick={s.showDialog("settings")}){Text("取消")}
            else if(s.dialog=="confirm-reset") TextButton(onClick={s.closeDialog()}){Text("取消")}
            else if(s.dialog=="tutorial") TextButton(onClick={s.closeDialog()}){Text("关闭引导")}
        })
}

@Composable private fun SettingsBody(s:GameState) {
    Text("旋转按钮",fontSize=13.sp,fontWeight=FontWeight.Bold,color=Green)
    Text("再点拼板按所选方向旋转。双向时默认顺时针。",fontSize=12.sp,lineHeight=18.sp,color=Brown)
    Row(horizontalArrangement=Arrangement.spacedBy(8.dp)){
        listOf(TurnMode.BOTH to "双向",TurnMode.CLOCKWISE to "仅顺时针",TurnMode.COUNTERCLOCKWISE to "仅逆时针").forEach{(mode,label)->
            val on=s.turnMode==mode
            ChoiceChip(label,on){s.chooseTurnMode(mode)}
        }
    }
    HorizontalDivider(color=Line)
    Text("辅助功能",fontSize=13.sp,fontWeight=FontWeight.Bold,color=Green)
    Row(Modifier.fillMaxWidth().clickable(role=Role.Switch){s.chooseReduceMotion(!s.reduceMotion)}.semantics{stateDescription=if(s.reduceMotion)"已开启" else "已关闭"},verticalAlignment=Alignment.CenterVertically){
        Text("减少动效",Modifier.weight(1f),fontSize=13.sp,color=Green)
        Switch(checked=s.reduceMotion,onCheckedChange={s.chooseReduceMotion(it)})
    }
}
@Composable private fun EndpointLabel(finish:Boolean,letter:String,onClick:(()->Unit)?) {
    val color=if(finish)Color(0xffa95837)else Green;val shape=RoundedCornerShape(50)
    Row(Modifier.clip(shape).background(Panel,shape).border(1.dp,if(onClick!=null)color else Line,shape).then(if(onClick!=null)Modifier.clickable(onClick=onClick).semantics{contentDescription=if(finish)"选择终点"else"选择起点"}else Modifier).padding(horizontal=8.dp,vertical=3.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(3.dp)){
        Icon(if(finish)Icons.Default.SportsScore else Icons.AutoMirrored.Filled.ArrowForward,null,Modifier.size(12.dp),tint=color)
        Text("${if(finish)"终点"else"起点"} ${letter.ifEmpty{"?"}}",fontSize=10.sp,fontWeight=FontWeight.Bold,color=color,maxLines=1)
    }
}
