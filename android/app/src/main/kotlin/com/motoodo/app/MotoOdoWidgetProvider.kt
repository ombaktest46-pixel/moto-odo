package com.motoodo.app

/**
 * Provider Widget 4x2 MOTO ODO (mendelegasikan seluruh siklus hidup ke OdoWidgetLargeProvider
 * agar tidak terjadi duplikasi logika maupun konflik broadcast).
 */
open class MotoOdoWidgetProvider : OdoWidgetLargeProvider()
