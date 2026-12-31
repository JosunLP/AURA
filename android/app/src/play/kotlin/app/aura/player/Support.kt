package app.aura.player

import android.app.Activity
import android.content.Context
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClient.BillingResponseCode
import com.android.billingclient.api.BillingClient.ProductType
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.ConsumeParams
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.ProductDetails.OneTimePurchaseOfferDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Voluntary payments through Google Play. They unlock nothing, so nobody records who made one.
 *
 * Google Play is only contacted once somebody opens the page for it, or if a payment is still unfinished: Google returns
 * the money if the app does not confirm a payment within three days.
 */
class Support(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "app.aura/support").apply { setMethodCallHandler(::onCall) }
    private val memory = activity.getSharedPreferences("support", Context.MODE_PRIVATE)
    private var products = emptyMap<String, ProductDetails>()
    private var giving: MethodChannel.Result? = null
    private var givingId: String? = null
    private val asking = mutableSetOf<MethodChannel.Result>()

    /** Counts how often payments were looked up. Only the latest time knows whether any is left. */
    private var lookups = 0
    private var closed = false

    private val client = lazy {
        BillingClient.newBuilder(activity.applicationContext)
            .setListener { result, purchases -> onMain { onPurchases(result, purchases.orEmpty()) } }
            .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
            .enableAutoServiceReconnection()
            .build()
    }

    /** Whoever waits for the connection; null as long as nobody has asked for one. */
    private var waiting: MutableList<(Boolean) -> Unit>? = null

    init {
        if (memory.getBoolean(UNFINISHED, false)) connect { if (it) finishPayments() }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        answer(null)
        asking.forEach { it.error("unavailable", null, null) }
        asking.clear()
        if (client.isInitialized()) client.value.endConnection()
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "way" -> result.success("play")
            "offers" -> offers(result)
            "give" -> give(call.arguments as String, result)
            else -> result.notImplemented()
        }
    }

    private fun offers(result: MethodChannel.Result) {
        asking += result
        load { offers, problem ->
            asking -= result
            if (offers == null) return@load result.error("unavailable", problem, null)
            result.success(offers.map { (product, price) ->
                mapOf("id" to product.productId, "price" to price.formattedPrice)
            })
        }
    }

    /** Asks Google Play for the amounts, smallest first. Null if it cannot be reached. */
    private fun load(then: (List<Pair<ProductDetails, OneTimePurchaseOfferDetails>>?, String?) -> Unit) =
        connect { connected ->
            if (!connected) return@connect then(null, null)
            finishPayments()
            val wanted = PRODUCTS.map {
                QueryProductDetailsParams.Product.newBuilder().setProductId(it).setProductType(ProductType.INAPP).build()
            }
            val question = QueryProductDetailsParams.newBuilder().setProductList(wanted).build()
            client.value.queryProductDetailsAsync(question) { answer, found ->
                onMain {
                    if (answer.responseCode != BillingResponseCode.OK) return@onMain then(null, answer.debugMessage)
                    val offers = found.productDetailsList
                        .mapNotNull { product -> product.oneTimePurchaseOfferDetails?.let { product to it } }
                        .sortedBy { (_, price) -> price.priceAmountMicros }
                    products = offers.associate { (product, _) -> product.productId to product }
                    then(offers, null)
                }
            }
        }

    private fun give(id: String, result: MethodChannel.Result) {
        if (giving != null) return result.success("failed")
        giving = result
        givingId = id
        products[id]?.let { return pay(it) }
        // The page can outlive the activity, and with it what was loaded for it.
        load { _, _ -> products[id]?.let(::pay) ?: answer("failed") }
    }

    private fun pay(product: ProductDetails) {
        // The app may be gone by the time the payment is complete.
        memory.edit().putBoolean(UNFINISHED, true).apply()
        val item = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(product).build()
        val flow = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(item)).build()
        val started = client.value.launchBillingFlow(activity, flow)
        // If it did start, the listener hears how it ended.
        if (started.responseCode != BillingResponseCode.OK) onPurchases(started, emptyList())
    }

    private fun onPurchases(result: BillingResult, purchases: List<Purchase>) {
        // An earlier payment that was still pending can complete while another one is being made.
        val own = purchases.filter { givingId in it.products }
        if (purchases.isEmpty() || own.isNotEmpty()) answer(
            when {
                result.responseCode == BillingResponseCode.USER_CANCELED -> "cancelled"
                result.responseCode != BillingResponseCode.OK -> "failed"
                own.any { it.purchaseState == Purchase.PurchaseState.PURCHASED } -> "given"
                else -> "pending"
            },
        )
        finishPayments()
    }

    private fun answer(outcome: String?) {
        giving?.success(outcome)
        giving = null
        givingId = null
    }

    /** Uses payments up, which confirms them and allows the next one. Those still pending have to wait. */
    private fun finishPayments() {
        val lookup = ++lookups
        val question = QueryPurchasesParams.newBuilder().setProductType(ProductType.INAPP).build()
        client.value.queryPurchasesAsync(question) { answer, purchases ->
            onMain {
                if (answer.responseCode != BillingResponseCode.OK || lookup != lookups) return@onMain
                memory.edit().putBoolean(UNFINISHED, purchases.isNotEmpty() || giving != null).apply()
                var open = purchases.size
                for (purchase in purchases.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }) {
                    val payment = ConsumeParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build()
                    client.value.consumeAsync(payment) { consumed, _ ->
                        onMain {
                            val done = consumed.responseCode == BillingResponseCode.OK && --open == 0
                            if (done && giving == null && lookup == lookups) {
                                memory.edit().putBoolean(UNFINISHED, false).apply()
                            }
                        }
                    }
                }
            }
        }
    }

    private fun connect(then: (Boolean) -> Unit) {
        if (client.isInitialized() && client.value.isReady) return then(true)
        waiting?.let {
            it += then
            return
        }
        waiting = mutableListOf(then)
        client.value.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) =
                onMain { connected(result.responseCode == BillingResponseCode.OK) }

            override fun onBillingServiceDisconnected() = onMain { connected(false) }
        })
    }

    private fun connected(success: Boolean) {
        val callers = waiting.orEmpty()
        waiting = null
        callers.forEach { it(success) }
    }

    /** Google does not promise on which thread it answers. */
    private fun onMain(action: () -> Unit) = activity.runOnUiThread { if (!closed) action() }

    private companion object {
        const val UNFINISHED = "unfinished"

        /** As created in the Play Console, see docs/release.md. Those that do not exist there are left out. */
        val PRODUCTS = listOf("support_small", "support_medium", "support_large")
    }
}
