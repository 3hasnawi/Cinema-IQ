package com.cinemaplus.rebuilt.ui.iptv

import android.app.Application
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.media.tv.TvContract
import android.os.Handler
import android.os.Looper
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.cinemaplus.rebuilt.data.iptv.Satellite
import com.cinemaplus.rebuilt.ui.*
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel

@Composable
internal fun TelevisionSources(onExit: () -> Unit) {
    val app = LocalContext.current.applicationContext as Application
    val supported by produceState<Boolean?>(null, app) {
        value = withContext(Dispatchers.IO) { runCatching { Satellite.inputs(app).isNotEmpty() }.getOrDefault(false) }
    }
    if (supported == null) return
    if (supported == false) {
        IptvTvScreen(onExit)
        return
    }
    val vm = viewModel<IptvTvViewModel>(key = "television-sources") { IptvTvViewModel(app, deferLoad = true) }
    val state by vm.state.collectAsState()
    var active by remember { mutableStateOf(false) }
    var localFocus by remember { mutableStateOf(true) }
    var denied by remember { mutableStateOf(false) }
    fun enter(local: Boolean) {
        localFocus = local
        denied = false
        vm.enterSource(local)
        active = true
    }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        if (it) enter(true) else denied = true
    }
    // Prefer the tuner on first entry. Only a saved external preference overrides it.
    var checkedResume by remember { mutableStateOf(false) }
    if (!checkedResume) {
        LaunchedEffect(state.storageLoading) {
            if (state.storageLoading) return@LaunchedEffect
            if (state.storageReady) {
                if (vm.prefersExternal() && state.sources.isNotEmpty()) enter(false)
                else if (app.checkSelfPermission(Satellite.PERMISSION) == PackageManager.PERMISSION_GRANTED) enter(true)
                else permission.launch(Satellite.PERMISSION)
            }
            checkedResume = true
        }
        return
    }
    if (active) {
        if (state.selectedId == Satellite.ID) ObserveStations(vm)
        IptvTvScreen(onExit = onExit, vm = vm, selectDish = {
            if (app.checkSelfPermission(Satellite.PERMISSION) == PackageManager.PERMISSION_GRANTED) enter(true)
            else { active = false; localFocus = true; permission.launch(Satellite.PERMISSION) }
        })
        return
    }
    if (state.storageReady && !denied) return
    BackHandler(onBack = onExit)
    val focus = remember { FocusRequester() }
    val window = LocalWindowInfo.current
    LaunchedEffect(window.isWindowFocused, state.storageLoading, denied) {
        if (window.isWindowFocused && !state.storageLoading) {
            withFrameNanos { }
            focus.requestFocus()
        }
    }
    Column(Modifier.fillMaxSize().background(Ink).padding(40.dp), Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
        Alignment.CenterHorizontally) {
        IptvSectionIcon(Modifier.size(60.dp), Brand.TextSecondary)
        Label("التلفزيون", 30, bold = true)
        if (state.storageLoading) {
            androidx.compose.material3.CircularProgressIndicator(color = Accent)
        } else if (!state.storageReady) {
            Label(state.message.orEmpty(), 16, Brand.Danger)
            IptvButton("العودة", Modifier.focusRequester(focus), onClick = onExit)
        } else {
            val button = Modifier.width(300.dp)
            IptvButton("الدش الداخلي", if (localFocus) button.focusRequester(focus) else button) {
                localFocus = true
                if (app.checkSelfPermission(Satellite.PERMISSION) == PackageManager.PERMISSION_GRANTED) enter(true)
                else permission.launch(Satellite.PERMISSION)
            }
            IptvButton(if (state.sources.isEmpty()) "إضافة مصدر خارجي" else "المصادر الخارجية",
                if (localFocus) button else button.focusRequester(focus)) { enter(false) }
            if (denied) Label("اسمح بقراءة قوائم التلفزيون من أذونات التطبيق لعرض قنوات الدش.", 15, Brand.TextSecondary)
        }
    }
}

@Composable
private fun ObserveStations(vm: IptvTvViewModel) {
    val resolver = LocalContext.current.contentResolver
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(vm, lifecycle) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            val changes = Channel<Unit>(Channel.CONFLATED)
            val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
                override fun onChange(selfChange: Boolean) { changes.trySend(Unit) }
            }
            val registered = runCatching {
                resolver.registerContentObserver(TvContract.Channels.CONTENT_URI, true, observer)
            }.isSuccess
            try {
                // Also refresh on return from the TV's own channel scan.
                vm.reload()
                for (change in changes) {
                    delay(600)
                    while (changes.tryReceive().isSuccess) delay(300)
                    if (!vm.state.value.busy && vm.state.value.selectedId == Satellite.ID) vm.reload()
                }
            } finally {
                if (registered) resolver.unregisterContentObserver(observer)
                changes.close()
            }
        }
    }
}
