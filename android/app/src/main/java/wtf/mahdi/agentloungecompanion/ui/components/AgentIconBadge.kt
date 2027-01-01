package wtf.mahdi.agentloungecompanion.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import wtf.mahdi.agentloungecompanion.protocol.AgentKind
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * Small circular brand badge for an agent (Claude, Codex, Antigravity).
 * Matches the macOS `AgentIconBadge` artwork.
 */
@Composable
fun AgentIconBadge(
    agent: AgentKind,
    modifier: Modifier = Modifier,
    size: Dp = 16.dp,
) {
    Canvas(modifier = modifier.size(size)) {
        val radius = this.size.minDimension / 2f
        val center = Offset(this.size.width / 2f, this.size.height / 2f)
        when (agent) {
            AgentKind.CLAUDE -> drawCircle(Color(0xFFD97757), radius, center)
            AgentKind.CODEX -> drawCircle(Color(0xFF18181F), radius, center)
            AgentKind.ANTIGRAVITY -> drawCircle(
                brush = Brush.linearGradient(
                    colors = listOf(Color(0xFF3B82F6), Color(0xFF704DED)),
                    start = Offset.Zero,
                    end = Offset(this.size.width, this.size.height),
                ),
                radius = radius,
                center = center,
            )
        }
        val inset = this.size.minDimension * 0.16f
        val inner = this.size.minDimension - inset * 2f
        translate(left = inset, top = inset) {
            scale(inner / 24f, inner / 24f, pivot = Offset.Zero) {
                when (agent) {
                    AgentKind.CLAUDE -> drawClaudeSpark()
                    AgentKind.CODEX -> drawCodexKnot()
                    AgentKind.ANTIGRAVITY -> drawAntigravityGlyph()
                }
            }
        }
        val borderWidth = (this.size.minDimension * 0.075f).coerceAtLeast(1f)
        drawCircle(
            color = Color.White.copy(alpha = 0.9f),
            radius = radius - borderWidth / 2f,
            center = center,
            style = Stroke(width = borderWidth),
        )
    }
}

private fun DrawScope.drawClaudeSpark() {
    val cx = 12f
    val cy = 12f
    val rayCount = 10
    for (i in 0 until rayCount) {
        val angle = (i.toDouble() / rayCount) * PI * 2.0 - PI / 2.0
        val outer = if (i % 2 == 0) 9.6f else 7.8f
        val inner = 2.0f
        drawLine(
            color = Color.White,
            start = Offset(cx + (cos(angle) * inner).toFloat(), cy + (sin(angle) * inner).toFloat()),
            end = Offset(cx + (cos(angle) * outer).toFloat(), cy + (sin(angle) * outer).toFloat()),
            strokeWidth = if (i % 2 == 0) 2.1f else 1.7f,
            cap = StrokeCap.Round,
        )
    }
    drawCircle(Color.White, radius = 2.4f, center = Offset(cx, cy))
}

private fun DrawScope.drawCodexKnot() {
    val stroke = Stroke(width = 1.75f, cap = StrokeCap.Round, join = StrokeJoin.Round)
    val cx = 12.0
    val cy = 12.0
    for (i in 0 until 6) {
        val angle = i * (PI / 3.0)
        val p0 = polar(cx, cy, 3.1, angle - 0.52)
        val p1 = polar(cx, cy, 8.6, angle - 0.42)
        val p2 = polar(cx, cy, 9.2, angle + 0.28)
        val p3 = polar(cx, cy, 3.6, angle + 0.58)
        val ctrl = polar(cx, cy, 10.8, angle - 0.08)
        val petal = Path().apply {
            moveTo(p0.x, p0.y)
            lineTo(p1.x, p1.y)
            quadraticTo(ctrl.x, ctrl.y, p2.x, p2.y)
            lineTo(p3.x, p3.y)
        }
        drawPath(petal, Color.White, style = stroke)
    }
}

private fun DrawScope.drawAntigravityGlyph() {
    val arch = Path().apply {
        moveTo(4.8f, 19.2f)
        cubicTo(7.4f, 11.2f, 9.6f, 3.8f, 12.0f, 3.8f)
        cubicTo(14.4f, 3.8f, 16.6f, 11.2f, 19.2f, 19.2f)
    }
    drawPath(arch, Color.White, style = Stroke(width = 2.9f, cap = StrokeCap.Round, join = StrokeJoin.Round))

    val lift = Path().apply {
        moveTo(8.0f, 15.6f)
        quadraticTo(12.0f, 12.4f, 16.0f, 15.6f)
    }
    drawPath(lift, Color.White.copy(alpha = 0.92f), style = Stroke(width = 2.1f, cap = StrokeCap.Round))
}

private fun polar(cx: Double, cy: Double, r: Double, angle: Double): Offset =
    Offset((cx + cos(angle) * r).toFloat(), (cy + sin(angle) * r).toFloat())
