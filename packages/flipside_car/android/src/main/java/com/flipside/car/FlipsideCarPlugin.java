package com.flipside.car;

import androidx.annotation.NonNull;
import androidx.car.app.connection.CarConnection;
import androidx.lifecycle.LiveData;
import androidx.lifecycle.Observer;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodChannel;

/** Reports Android Auto connection changes to Dart on com.flipside/car. */
public class FlipsideCarPlugin implements FlutterPlugin {
    private MethodChannel channel;
    private LiveData<Integer> type;
    private final Observer<Integer> observer = t -> {
        if (channel != null) channel.invokeMethod("car", connected(t));
    };

    private static boolean connected(Integer t) {
        return t != null && t != CarConnection.CONNECTION_TYPE_NOT_CONNECTED;
    }

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        channel = new MethodChannel(binding.getBinaryMessenger(), "com.flipside/car");
        type = new CarConnection(binding.getApplicationContext()).getType();
        channel.setMethodCallHandler((call, result) -> {
            if (call.method.equals("current")) {
                result.success(connected(type.getValue()));
            } else {
                result.notImplemented();
            }
        });
        type.observeForever(observer);
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        if (type != null) type.removeObserver(observer);
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
        type = null;
    }
}
