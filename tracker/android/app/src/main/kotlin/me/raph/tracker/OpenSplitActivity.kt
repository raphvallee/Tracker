package me.raph.tracker

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/**
 * What other apps open a split with. It shows nothing and only passes the
 * split on, so that nothing but its address reaches [MainActivity]:
 *
 * - Started by another app itself, MainActivity is made a second time for an
 *   app that waits for a result. Two engines each save their own running
 *   workout over the other's, so it has to undo that copy. Here there is none.
 * - Flutter takes orders from the extras of an intent, and a web page can put
 *   some in its link: one closed the app at once.
 * - Android closes the process it cannot hand a link to, and one of half a
 *   megabyte is too long. So this has a process of its own in the manifest.
 */
class OpenSplitActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // No real address is this long. The app says that it cannot open it.
        val uri = intent.dataString?.take(MAX_ADDRESS)?.let(Uri::parse)
        val split = Intent(Intent.ACTION_VIEW, uri, this, MainActivity::class.java)
        val grant = intent.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION
        try {
            startActivity(split.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or grant))
        } catch (e: SecurityException) {
            // The other app has already taken its file back: without the right
            // to read it, MainActivity says it cannot be opened.
            startActivity(split.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
        finish()
    }

    private companion object {
        const val MAX_ADDRESS = 50_000
    }
}
