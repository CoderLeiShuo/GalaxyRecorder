package com.leishuo.galaxyrecorder
import org.junit.Test
import org.junit.Assert.*
class RecorderHotspotTest {
 @Test fun readsTheCarQrEncryptionAndHiddenFlags(){
  assertEquals("WPA3", RecorderHotspot.type(mapOf("type" to "wpa3"), "carpass123"))
  assertEquals("SAE", RecorderHotspot.type(mapOf("type" to "SAE"), "carpass123"))
  assertEquals("WPA", RecorderHotspot.type(mapOf<String, Any?>(), "carpass123"))
  assertEquals("NOPASS", RecorderHotspot.type(mapOf<String, Any?>(), ""))
  assertTrue(RecorderHotspot.hidden(mapOf("hidden" to true)))
  assertTrue(RecorderHotspot.hidden(mapOf("hidden" to "TRUE")))
  assertFalse(RecorderHotspot.hidden(mapOf<String, Any?>()))
  assertFalse(RecorderHotspot.hidden(mapOf("hidden" to "false")))
 }
 @Test fun mapsTheQrTypeToTheSystemPassphraseMode(){
  assertEquals("WPA3", RecorderHotspot.passphrase("WPA3"))
  assertEquals("WPA3", RecorderHotspot.passphrase("SAE"))
  assertEquals("WPA2", RecorderHotspot.passphrase("WPA"))
  assertEquals("WPA2", RecorderHotspot.passphrase("WPA2"))
  assertEquals("NOPASS", RecorderHotspot.passphrase("NOPASS"))
 }
}
