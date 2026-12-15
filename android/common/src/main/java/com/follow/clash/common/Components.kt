package com.follow.clash.common

import android.content.ComponentName

object Components {
    const val PACKAGE_NAME = "com.follow.clashhx"
    private const val CLASS_PACKAGE_NAME = "com.follow.clash"

    val mainActivity =
        ComponentName(GlobalState.packageName, "${CLASS_PACKAGE_NAME}.MainActivity")

    val quickActionActivity =
        ComponentName(GlobalState.packageName, "${CLASS_PACKAGE_NAME}.QuickActionActivity")

    val serviceBroadcastReceiver =
<<<<<<< HEAD
        ComponentName(GlobalState.packageName, "${CLASS_PACKAGE_NAME}.ServiceBroadcastReceiver")
=======
        ComponentName(GlobalState.packageName, "${PACKAGE_NAME}.ServiceBroadcastReceiver")

    val bootRestoreReceiver =
        ComponentName(GlobalState.packageName, "${PACKAGE_NAME}.BootRestoreReceiver")
>>>>>>> dc3f620159197a3bfeb99f6d70185266d314de42
}
