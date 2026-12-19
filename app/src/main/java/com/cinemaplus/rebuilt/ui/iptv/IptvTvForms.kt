package com.cinemaplus.rebuilt.ui.iptv

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Check
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.tv.material3.Button as TvButton
import androidx.tv.material3.ButtonDefaults as TvButtonDefaults
import com.cinemaplus.rebuilt.data.iptv.*
import com.cinemaplus.rebuilt.ui.*

internal val LocalIptvCompactControls = staticCompositionLocalOf { false }

@Composable internal fun IptvButton(text: String, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    val compact = LocalIptvCompactControls.current
    TvButton(onClick, modifier.heightIn(min = 46.dp), enabled = enabled,
        colors = TvButtonDefaults.colors(containerColor = if (compact) androidx.compose.ui.graphics.Color.White.copy(alpha = .04f) else Glass,
            contentColor = Brand.TextPrimary, focusedContainerColor = if (compact) IptvTvGlass.Focus else androidx.compose.ui.graphics.Color.White,
            focusedContentColor = if (compact) Brand.TextPrimary else Ink),
        scale = if (compact) TvButtonDefaults.scale(focusedScale = 1f, pressedScale = 1f) else TvButtonDefaults.scale(),
        shape = TvButtonDefaults.shape(if (compact) RoundedCornerShape(10.dp) else RoundedCornerShape(50)),
        contentPadding = PaddingValues(horizontal = 20.dp, vertical = 8.dp)) {
        androidx.tv.material3.Text(text, fontFamily = TvTypeface, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
    }
}

@Composable internal fun IptvDialog(title: String, onDismiss: () -> Unit, first: FocusRequester? = null,
    compact: Boolean = false, sourceForm: Boolean = false, content: @Composable ColumnScope.() -> Unit) {
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        val window = LocalWindowInfo.current
        val keyboard = LocalSoftwareKeyboardController.current
        val focus = LocalFocusManager.current
        var focusedOnce by remember { mutableStateOf(false) }
        // Request inside the dialog's own focused window, once only; IME dismissal must not refocus the first control.
        LaunchedEffect(first, window.isWindowFocused) {
            if (first != null && window.isWindowFocused && !focusedOnce) repeat(24) {
                withFrameNanos { }
                if (runCatching { first.requestFocus() }.getOrDefault(false)) { focusedOnce = true; return@LaunchedEffect }
            }
        }
        DisposableEffect(Unit) { onDispose { runCatching { keyboard?.hide(); focus.clearFocus(force = true) } } }
        BoxWithConstraints(Modifier.fillMaxSize().safeDrawingPadding().imePadding(), contentAlignment = Alignment.Center) {
            val width = if (sourceForm) Modifier.widthIn(max = 670.dp).fillMaxWidth(.94f) else if (compact) Modifier.widthIn(max = 420.dp).fillMaxWidth(.94f) else Modifier.fillMaxWidth(
                if (com.cinemaplus.rebuilt.ui.mobile.usesTelevisionInterface(androidx.compose.ui.platform.LocalContext.current)) .67f else .96f)
            Surface(width.heightIn(max = maxHeight * (if (sourceForm) .96f else .88f)), color = if (compact) androidx.compose.ui.graphics.Color.Transparent else Panel.copy(alpha = .98f),
                shape = RoundedCornerShape(24.dp), border = BorderStroke(1.dp, if (compact) IptvTvGlass.Hairline else Brand.BorderStrong)) {
                CompositionLocalProvider(LocalIptvCompactControls provides compact) {
                Column(Modifier.then(when {
                    sourceForm -> Modifier.background(Brush.linearGradient(listOf(Color(0xFF293544), Color(0xFF181E28))))
                    compact -> Modifier.background(IptvTvGlass.PanelBrush)
                    else -> Modifier
                }).padding(if (sourceForm) 22.dp else 28.dp).verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(if (sourceForm) 9.dp else 15.dp)) {
                    if (sourceForm) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        IptvSectionIcon(Modifier.size(28.dp), Accent)
                        Label(title, 20, bold = true, modifier = Modifier.weight(1f))
                        Icon(Icons.Rounded.Lock, null, Modifier.size(16.dp), tint = Brand.TextSecondary)
                        Label("حفظ مشفّر على الجهاز", 12, Brand.TextSecondary)
                    } else Label(title, 22, bold = true)
                    content()
                }
                }
            }
        }
    }
}

@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable internal fun IptvSourceForm(existing: IptvSource?, state: IptvState, cancel: () -> Unit, save: (IptvSource) -> Unit) {
    var name by rememberSaveable { mutableStateOf(existing?.name.orEmpty()) }
    var kind by rememberSaveable { mutableStateOf(existing?.kind ?: IptvKind.M3U) }
    var address by remember { mutableStateOf(existing?.address.orEmpty()) }
    var user by remember { mutableStateOf(existing?.username.orEmpty()) }
    var password by remember { mutableStateOf(existing?.password.orEmpty()) }
    var http by rememberSaveable { mutableStateOf(existing?.allowHttp ?: false) }
    var output by rememberSaveable { mutableStateOf(existing?.output ?: IptvOutput.Hls) }
    var error by remember { mutableStateOf<String?>(null) }
    val first = remember { FocusRequester() }
    val television = com.cinemaplus.rebuilt.ui.mobile.usesTelevisionInterface(LocalContext.current)
    val targets = remember { IptvSourceControl.entries.associateWith { FocusRequester() } }
    val otherType = remember { FocusRequester() }
    var pending by remember { mutableStateOf(IptvSourceControl.Type) }
    var editing by remember { mutableStateOf<IptvSourceControl?>(null) }
    val canConnect = !state.busy && address.isNotBlank() &&
        (!television || kind == IptvKind.M3U || (user.isNotBlank() && password.isNotEmpty()))
    fun control(node: IptvSourceControl): Modifier {
        if (!television) return Modifier
        val before = IptvSourceFocus.move(node, -1, kind, canConnect)
        val after = IptvSourceFocus.move(node, 1, kind, canConnect)
        return Modifier.focusRequester(targets.getValue(node)).focusProperties {
            up = if (before == node) FocusRequester.Cancel else targets.getValue(before)
            down = if (after == node) FocusRequester.Cancel else targets.getValue(after)
            previous = targets.getValue(IptvSourceFocus.move(node, -1, kind, canConnect, true))
            next = targets.getValue(IptvSourceFocus.move(node, 1, kind, canConnect, true))
            if (kind == IptvKind.Xtream) {
                if (node == IptvSourceControl.Output) left = targets.getValue(IptvSourceControl.Http)
                if (node == IptvSourceControl.Http) right = targets.getValue(IptvSourceControl.Output)
            }
            if (node == IptvSourceControl.Connect) { left = targets.getValue(IptvSourceControl.Cancel); right = FocusRequester.Cancel }
            if (node == IptvSourceControl.Cancel) { left = FocusRequester.Cancel; right = if (canConnect) targets.getValue(IptvSourceControl.Connect) else FocusRequester.Cancel }
        }
    }
    val edited = editing
    fun finishEdit(advance: Boolean) {
        if (edited == null) return
        pending = if (advance) IptvSourceFocus.move(edited, 1, kind, canConnect) else edited
        editing = null
    }
    IptvDialog(if (television && existing == null) "إضافة مصدر خارجي" else if (existing == null) "إضافة مصدر IPTV" else "تعديل المصدر",
        { if (television && edited != null) { pending = edited; editing = null } else cancel() },
        if (television) null else first, sourceForm = television) {
        val window = LocalWindowInfo.current
        val inputMode = androidx.compose.ui.platform.LocalInputModeManager.current
        val imeVisible = WindowInsets.isImeVisible
        // Keep one dialog window and restore browse focus only after the IME has actually closed.
        LaunchedEffect(edited, pending, window.isWindowFocused, imeVisible) {
            if (television && edited == null && window.isWindowFocused && !imeVisible) repeat(24) {
                inputMode.requestInputMode(androidx.compose.ui.input.InputMode.Keyboard)
                withFrameNanos { }
                if (runCatching { targets.getValue(pending).requestFocus() }.getOrDefault(false)) return@LaunchedEffect
            }
        }
        val keyboard = LocalSoftwareKeyboardController.current
        val manager = LocalFocusManager.current
        fun closeKeyboard() { keyboard?.hide(); manager.clearFocus(force = true) }
        fun inputActions() = KeyboardActions(onNext = {
            manager.moveFocus(FocusDirection.Next)
        }, onDone = { closeKeyboard() })
        LaunchedEffect(state.busy) {
            if (television && state.busy) repeat(24) {
                withFrameNanos { }
                if (runCatching { targets.getValue(IptvSourceControl.Cancel).requestFocus() }.getOrDefault(false)) return@LaunchedEffect
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(if (television) 8.dp else 16.dp)) {
            val m3u = if (kind == IptvKind.M3U) targets.getValue(IptvSourceControl.Type) else otherType
            val xtream = if (kind == IptvKind.Xtream) targets.getValue(IptvSourceControl.Type) else otherType
            SourceChoice(television, "M3U", kind == IptvKind.M3U,
                if (!television) Modifier.focusRequester(first) else Modifier.focusRequester(m3u).focusProperties {
                    left = xtream; right = FocusRequester.Cancel; down = targets.getValue(IptvSourceControl.Name); next = down; previous = targets.getValue(IptvSourceControl.Cancel)
                }, !state.busy) { error = null; kind = IptvKind.M3U }
            SourceChoice(television, "Xtream", kind == IptvKind.Xtream,
                if (!television) Modifier else Modifier.focusRequester(xtream).focusProperties {
                    right = m3u; left = FocusRequester.Cancel; down = targets.getValue(IptvSourceControl.Name); next = down; previous = targets.getValue(IptvSourceControl.Cancel)
                }, !state.busy) { error = null; kind = IptvKind.Xtream }
        }
        IptvSourceInput("اسم المصدر", name, !state.busy, television, control(IptvSourceControl.Name),
            options = KeyboardOptions(imeAction = ImeAction.Next), actions = inputActions(),
            change = { name = it.take(100) }, editing = edited == IptvSourceControl.Name, finish = ::finishEdit, edit = { editing = IptvSourceControl.Name })
        val addressAction = if (kind == IptvKind.Xtream) ImeAction.Next else ImeAction.Done
        IptvSourceInput(if (kind == IptvKind.M3U) "رابط قائمة M3U" else "عنوان خادم Xtream", address, !state.busy, television,
            control(IptvSourceControl.Address), options = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = addressAction),
            actions = inputActions(), change = { address = it.take(8192) }, editing = edited == IptvSourceControl.Address, finish = ::finishEdit, edit = { editing = IptvSourceControl.Address })
        if (kind == IptvKind.Xtream) {
            IptvSourceInput("اسم المستخدم", user, !state.busy, television, control(IptvSourceControl.User),
                options = KeyboardOptions(imeAction = ImeAction.Next), actions = inputActions(),
                change = { user = it.take(1024) }, editing = edited == IptvSourceControl.User, finish = ::finishEdit, edit = { editing = IptvSourceControl.User })
            IptvSourceInput("كلمة المرور", password, !state.busy, television, control(IptvSourceControl.Password), secret = true,
                options = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Done), actions = inputActions(),
                change = { password = it.take(4096) }, editing = edited == IptvSourceControl.Password, finish = ::finishEdit, edit = { editing = IptvSourceControl.Password })
        }
        if (television) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (kind == IptvKind.Xtream) SourceChoice(true,
                    if (output == IptvOutput.Hls) "صيغة البث  ·  HLS" else "صيغة البث  ·  MPEG-TS",
                    false, control(IptvSourceControl.Output), !state.busy) {
                    output = if (output == IptvOutput.Hls) IptvOutput.TransportStream else IptvOutput.Hls
                }
                SourceChoice(true, "السماح باتصال HTTP", http, control(IptvSourceControl.Http), !state.busy) { http = !http }
            }
            Label(if (http) "الاتصال عبر HTTP قد يكشف بيانات اشتراكك." else "استخدم HTTPS لحماية بياناتك. فعّل HTTP فقط إذا احتاجه المزوّد.",
                12, if (http) Accent else Brand.TextSecondary)
        } else {
            if (kind == IptvKind.Xtream) IptvButton(if (output == IptvOutput.Hls) "صيغة البث: HLS (مفضّل)" else "صيغة البث: MPEG-TS", control(IptvSourceControl.Output), enabled = !state.busy) {
                output = if (output == IptvOutput.Hls) IptvOutput.TransportStream else IptvOutput.Hls
            }
            IptvButton(if (http) "✓ السماح باتصال HTTP لهذا المصدر" else "السماح باتصال HTTP لهذا المصدر", control(IptvSourceControl.Http), enabled = !state.busy) { http = !http }
            Label("فعّل HTTP إذا كان رابط المصدر أو بعض قنواته غير مشفّر. قد تمر بيانات الاشتراك دون تشفير؛ يُفضّل HTTPS.", 12, Brand.TextTertiary)
        }
        (error ?: state.message)?.let { Label(it, 13, Brand.Danger) }
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            SourceChoice(television, if (state.busy) "جارٍ الاتصال…" else "اتصال وحفظ", false, control(IptvSourceControl.Connect), canConnect, primary = true) {
                closeKeyboard()
                try {
                    val raw = address.trim().let { if (it.contains("://")) it else "https://$it" }
                    val source = IptvSource(id = existing?.id ?: java.util.UUID.randomUUID().toString(), name = name, kind = kind,
                        address = raw, username = if (kind == IptvKind.Xtream) user.trim() else "",
                        password = if (kind == IptvKind.Xtream) password else "", allowHttp = http, output = output).validated()
                    error = null; save(source)
                } catch (e: Exception) { error = iptvMessage(e) }
            }
            SourceChoice(television, "إلغاء", false, control(IptvSourceControl.Cancel), true) { closeKeyboard(); cancel() }
        }
        if (!television) Label("تحفظ بيانات المصدر مشفّرة على هذا الجهاز، دون مزامنتها مع الحساب. Xtream للقنوات المباشرة فقط.", 12, Brand.TextTertiary)
    }
}

@Composable private fun IptvSourceInput(label: String, value: String, enabled: Boolean, television: Boolean,
    modifier: Modifier, secret: Boolean = false, options: KeyboardOptions, actions: KeyboardActions,
    change: (String) -> Unit, editing: Boolean, finish: (Boolean) -> Unit, edit: () -> Unit) {
    if (television) IptvTvInput(label, value, enabled, secret, modifier, editing, options, change, finish, edit)
    else OutlinedTextField(value, change, label = { Text(label) }, singleLine = true, enabled = enabled,
        modifier = modifier.fillMaxWidth(), visualTransformation = if (secret) PasswordVisualTransformation() else androidx.compose.ui.text.input.VisualTransformation.None,
        keyboardOptions = options, keyboardActions = actions)
}

@Composable private fun RowScope.SourceChoice(television: Boolean, text: String, selected: Boolean,
    modifier: Modifier, enabled: Boolean, primary: Boolean = false, click: () -> Unit) {
    if (!television) {
        IptvButton(if (selected) "✓ $text" else text, modifier, enabled, click)
        return
    }
    var focused by remember { mutableStateOf(false) }
    val tint = when {
        !enabled -> Brand.TextTertiary
        focused || primary -> Ink
        selected -> Accent
        else -> Brand.TextPrimary
    }
    TvButton(click, modifier.weight(1f).height(46.dp).onFocusChanged { focused = it.isFocused }, enabled = enabled,
        shape = TvButtonDefaults.shape(RoundedCornerShape(13.dp)), scale = TvButtonDefaults.scale(focusedScale = 1f),
        colors = TvButtonDefaults.colors(containerColor = when {
            primary -> Accent
            selected -> Accent.copy(alpha = .15f)
            else -> Color.White.copy(alpha = .07f)
        }, focusedContainerColor = Color.White, disabledContainerColor = Color.White.copy(alpha = .035f)),
        contentPadding = PaddingValues(horizontal = 10.dp)) {
        Row(Modifier.fillMaxWidth(), Arrangement.Center, Alignment.CenterVertically) {
            if (selected) {
                Icon(Icons.Rounded.Check, null, Modifier.size(18.dp), tint = tint)
                Spacer(Modifier.width(7.dp))
            }
            Label(text, 15, tint, bold = selected || focused || primary, lines = 1)
        }
    }
}
