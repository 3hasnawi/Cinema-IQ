package com.cinemaplus.rebuilt.ui.iptv

import android.content.Context
import android.text.Editable
import android.text.InputFilter
import android.text.InputType
import android.text.TextWatcher
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.border
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.Icon
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.cinemaplus.rebuilt.ui.*

/** Browsing a TV form must not activate the IME; OK explicitly opens the field editor. */
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable internal fun IptvTvInput(label: String, value: String, enabled: Boolean, secret: Boolean,
    modifier: Modifier, editing: Boolean, options: androidx.compose.foundation.text.KeyboardOptions,
    change: (String) -> Unit, finish: (Boolean) -> Unit, edit: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(13.dp)
    val highlight = focused || editing
    val reveal = remember { BringIntoViewRequester() }
    val imeVisible = WindowInsets.isImeVisible
    LaunchedEffect(editing, imeVisible) {
        if (editing) {
            // The TV keyboard shrinks the dialog after the native editor has already taken focus.
            withFrameNanos { }
            reveal.bringIntoView()
            kotlinx.coroutines.delay(320)
            reveal.bringIntoView()
        }
    }
    val field = if (editing) Modifier else modifier.onFocusChanged { focused = it.isFocused }
        .clickable(interactionSource = null, indication = null, onClick = edit)
    Row(field.bringIntoViewRequester(reveal).fillMaxWidth().heightIn(min = 51.dp)
        .background(if (highlight) Accent.copy(alpha = .10f) else Color.White.copy(alpha = .05f), shape)
        .border(if (highlight) 2.dp else 1.dp, if (highlight) Accent else IptvTvGlass.Hairline, shape)
        .padding(horizontal = 16.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        val icon = when {
            secret -> Icons.Rounded.Lock
            label == "اسم المستخدم" -> Icons.Rounded.Person
            label == "اسم المصدر" -> Icons.Rounded.Edit
            else -> Icons.Rounded.List
        }
        Icon(icon, null, Modifier.size(20.dp), tint = if (highlight) Accent else Brand.TextSecondary)
        Label(label, 14, if (highlight) Accent else Brand.TextPrimary, bold = true, modifier = Modifier.width(158.dp), lines = 1)
        if (editing) {
            Box(Modifier.weight(1f)) {
                IptvTvFieldEditor(label, value, options.keyboardType, secret,
                    when { secret -> 4096; options.keyboardType == KeyboardType.Uri -> 8192; label == "اسم المصدر" -> 100; else -> 1024 },
                    options.imeAction, change, finish)
            }
        } else {
            val hint = when {
                label == "اسم المصدر" -> "اختياري"
                label.contains("Xtream") -> "https://server.example:8080"
                label.contains("M3U") -> "https://example.com/list.m3u"
                else -> "اضغط OK للإدخال"
            }
            Label(if (value.isEmpty()) hint else if (secret) "•".repeat(value.length.coerceAtMost(16)) else value,
                14, if (value.isEmpty()) Brand.TextTertiary else Brand.TextPrimary, modifier = Modifier.weight(1f), lines = 1)
        }
    }
}

/** A native editor releases its actual Android input connection when the field leaves composition. */
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable internal fun IptvTvFieldEditor(label: String, initial: String, keyboardType: KeyboardType,
    secret: Boolean, limit: Int, imeAction: ImeAction, change: (String) -> Unit, finish: (Boolean) -> Unit) {
    val onFinish by rememberUpdatedState(finish)
    val onChange by rememberUpdatedState(change)
    var input by remember { mutableStateOf<EditText?>(null) }
    val context = LocalContext.current
    val imm = remember(context) { context.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager }
    val manager = LocalFocusManager.current
    val window = LocalWindowInfo.current
    val imeVisible = WindowInsets.isImeVisible
    val fontPixels = with(LocalDensity.current) { 15.sp.toPx() }
    var requested by remember { mutableStateOf(false) }
    var hadIme by remember { mutableStateOf(false) }
    var finished by remember { mutableStateOf(false) }
    fun hide() { input?.let { imm.hideSoftInputFromWindow(it.windowToken, 0); it.clearFocus() }; manager.clearFocus(force = true) }
    fun close(advance: Boolean) {
        if (finished) return
        finished = true
        hide()
        onFinish(advance)
    }
    BackHandler { close(false) }
    AndroidView(factory = { ctx ->
        EditText(ctx).apply {
            isSaveEnabled = false
            setSingleLine(true)
            inputType = InputType.TYPE_CLASS_TEXT or when {
                secret -> InputType.TYPE_TEXT_VARIATION_PASSWORD
                keyboardType == KeyboardType.Uri -> InputType.TYPE_TEXT_VARIATION_URI
                else -> InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            }
            imeOptions = if (imeAction == ImeAction.Next) EditorInfo.IME_ACTION_NEXT else EditorInfo.IME_ACTION_DONE
            imeOptions = imeOptions or EditorInfo.IME_FLAG_NO_FULLSCREEN or EditorInfo.IME_FLAG_NO_EXTRACT_UI
            filters = arrayOf(InputFilter.LengthFilter(limit))
            background = null
            typeface = androidx.core.content.res.ResourcesCompat.getFont(ctx, com.cinemaplus.rebuilt.R.font.cairo_regular)
            setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX, fontPixels)
            setTextColor(Brand.TextPrimary.toArgb())
            highlightColor = Accent.copy(alpha = .35f).toArgb()
            gravity = Gravity.END or Gravity.CENTER_VERTICAL
            textDirection = View.TEXT_DIRECTION_FIRST_STRONG
            setPadding(0, 0, 0, 0)
            setText(initial); setSelection(text.length)
            contentDescription = label
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) { onChange(s?.toString().orEmpty()) }
                override fun afterTextChanged(s: Editable?) = Unit
            })
            setOnEditorActionListener { _, action, _ ->
                if (action == EditorInfo.IME_ACTION_NEXT || action == EditorInfo.IME_ACTION_DONE) { close(action == EditorInfo.IME_ACTION_NEXT); true } else false
            }
            setOnKeyListener { _, code, event ->
                if (code == KeyEvent.KEYCODE_ENTER || code == KeyEvent.KEYCODE_NUMPAD_ENTER) {
                    if (event.action == KeyEvent.ACTION_UP) close(imeAction == ImeAction.Next)
                    true
                } else if (code == KeyEvent.KEYCODE_DPAD_DOWN &&
                    androidx.core.view.ViewCompat.getRootWindowInsets(this)
                        ?.isVisible(androidx.core.view.WindowInsetsCompat.Type.ime()) != true) {
                    if (event.action == KeyEvent.ACTION_UP) close(true)
                    true
                } else false
            }
            input = this
        }
    }, onRelease = { editor ->
        imm.hideSoftInputFromWindow(editor.windowToken, 0)
        editor.clearFocus()
    }, modifier = Modifier.fillMaxWidth().height(38.dp))
    LaunchedEffect(input, window.isWindowFocused) {
        if (window.isWindowFocused && input != null && !requested) repeat(24) {
            withFrameNanos { }
            if (input?.requestFocus() == true) {
                requested = true; withFrameNanos { }; imm.showSoftInput(input, InputMethodManager.SHOW_IMPLICIT)
                return@LaunchedEffect
            }
        }
    }
    LaunchedEffect(imeVisible) {
        if (imeVisible) hadIme = true
        else if (hadIme) close(false)
    }
}
