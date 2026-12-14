<#
  End-to-end check of the whole order flow against a running API, one role at a time:
    customer places an order -> store accepts, packs, marks ready -> rider claims, picks up, delivers -> admin sees it.
  Also runs an online (mock Razorpay) payment and checks that role rules are enforced.

  Usage:  .\scripts\smoke-test.ps1                      (local API on http://localhost:5116)
          .\scripts\smoke-test.ps1 -Api https://your-api.onrender.com
  Needs the demo users from the seed data and an OTP that the API returns (Otp__ExposeInResponse=true or DevFixedCode).
#>
param([string]$Api = "http://localhost:5116")
$ErrorActionPreference = "Stop"

function Call($method, $path, $token, $body) {
    $headers = @{}
    if ($token) { $headers.Authorization = "Bearer $token" }
    $json = if ($null -ne $body) { $body | ConvertTo-Json -Depth 6 } else { $null }
    Invoke-RestMethod -Method $method -Uri "$Api$path" -Headers $headers -ContentType "application/json" -Body $json
}

function Expect-Fail($status, [scriptblock]$action, $what) {
    try { & $action; throw "Expected HTTP $status for: $what" }
    catch [System.Net.WebException] {
        $code = [int]$_.Exception.Response.StatusCode
        if ($code -ne $status) { throw "Expected HTTP $status but got $code for: $what" }
        Write-Host "  ok  $what -> $code" -ForegroundColor DarkGray
    }
    catch { if ($_.Exception.Response) {
        $code = [int]$_.Exception.Response.StatusCode
        if ($code -ne $status) { throw "Expected HTTP $status but got $code for: $what" }
        Write-Host "  ok  $what -> $code" -ForegroundColor DarkGray } else { throw } }
}

function Login($phone) {
    $otp = Call POST "/api/auth/otp/request" $null @{ phone = $phone }
    if (-not $otp.devCode) { throw "API did not return a dev OTP. Enable Otp__ExposeInResponse for testing." }
    $auth = Call POST "/api/auth/otp/verify" $null @{ phone = $phone; code = $otp.devCode }
    Write-Host ("Signed in {0} as {1} [{2}]" -f $phone, $auth.user.name, ($auth.user.roles -join ", ")) -ForegroundColor Cyan
    return $auth
}

function Step($text) { Write-Host "-> $text" -ForegroundColor Yellow }

Step "Health"
Invoke-RestMethod "$Api/health" | Out-Null

$customer = Login "9000000004"
$staff    = Login "9000000002"
$rider    = Login "9000000003"
$admin    = Login "9000000001"
$c = $customer.accessToken; $s = $staff.accessToken; $r = $rider.accessToken; $a = $admin.accessToken

Step "Customer: pick address and find the store that serves it"
$address = (Call GET "/api/addresses" $c)[0]
$near = Call GET "/api/stores/nearest?lat=$($address.latitude)&lng=$($address.longitude)" $null
Write-Host "  Store: $($near.store.name), $($near.distanceKm) km, ETA $($near.etaMinutes) min"

Step "Customer: browse and fill the cart"
$cats = Call GET "/api/catalog/categories" $null
$products = Call GET "/api/catalog/products?storeId=$($near.store.id)&inStockOnly=true&pageSize=3" $null
Write-Host "  $($cats.Count) categories, first products: $(($products.items | ForEach-Object name) -join ', ')"
Call DELETE "/api/cart" $c | Out-Null
foreach ($p in $products.items) { $cart = Call PUT "/api/cart/items?storeId=$($near.store.id)" $c @{ productId = $p.id; quantity = 1 } }
Write-Host "  Cart: $($cart.itemCount) items, total Rs.$($cart.total)"

Step "Role checks"
Expect-Fail 403 { Call GET "/api/admin/users" $c } "customer cannot list users"
Expect-Fail 403 { Call GET "/api/store/orders" $r } "rider cannot open the store queue"
Expect-Fail 401 { Call GET "/api/me" $null } "anonymous cannot read /me"

Step "Customer: place a cash-on-delivery order"
$order = Call POST "/api/orders" $c @{ addressId = $address.id; slotType = "Express"; paymentMethod = "CashOnDelivery" }
Write-Host "  Order $($order.orderNumber) is $($order.status), delivery code $($order.deliveryCode)"

Step "Store: inventory"
$inv = Call GET "/api/store/inventory?search=$([uri]::EscapeDataString($products.items[0].name))" $s
$low = Call GET "/api/store/inventory?lowStockOnly=true&pageSize=5" $s
$adj = Call POST "/api/store/inventory/$($inv.items[0].productId)/adjust" $s @{ delta = 1 }
Write-Host "  $($inv.items[0].productName): $($inv.items[0].quantity) -> $($adj.quantity); $($low.total) low-stock items"

Step "Store: accept, pack, ready"
$queue = Call GET "/api/store/orders" $s
if (-not ($queue.items | Where-Object id -eq $order.id)) { throw "Order not in store queue" }
Call POST "/api/store/orders/$($order.id)/accept" $s | Out-Null
Call POST "/api/store/orders/$($order.id)/start-packing" $s | Out-Null

Step "Rider: go online, claim while packing"
Call PUT "/api/rider/status" $r @{ isOnline = $true } | Out-Null
$available = Call GET "/api/rider/available" $r
if (-not ($available | Where-Object id -eq $order.id)) { throw "Order not offered to rider" }
$claimed = Call POST "/api/rider/orders/$($order.id)/claim" $r
if ($claimed.deliveryCode) { throw "Rider must not see the delivery code" }
Expect-Fail 409 { Call POST "/api/rider/orders/$($order.id)/pickup" $r } "rider cannot pick up before it is packed"

Call POST "/api/store/orders/$($order.id)/ready" $s | Out-Null
Call POST "/api/rider/orders/$($order.id)/pickup" $r | Out-Null
Call POST "/api/rider/location" $r @{ latitude = 23.0380; longitude = 72.5595 } | Out-Null
Expect-Fail 400 { Call POST "/api/rider/orders/$($order.id)/deliver" $r @{ deliveryCode = "0000" } } "wrong delivery code is refused"
$done = Call POST "/api/rider/orders/$($order.id)/deliver" $r @{ deliveryCode = $order.deliveryCode }
Write-Host "  Final status: $($done.status), payment $($done.paymentStatus)"
if ($done.status -ne "Delivered") { throw "Order not delivered" }

Step "Customer: sees the full history"
$mine = Call GET "/api/orders/$($order.id)" $c
Write-Host "  History: $(($mine.history | ForEach-Object status) -join ' > ')"

Step "Customer: online payment (mock Razorpay) and cancellation"
Call PUT "/api/cart/items" $c @{ productId = $products.items[0].id; quantity = 2 } | Out-Null
$online = Call POST "/api/orders" $c @{ addressId = $address.id; paymentMethod = "Online" }
$pay = Call POST "/api/payments/orders/$($online.id)" $c
$checkout = Call POST "/api/payments/mock-checkout/$($pay.providerOrderId)" $c @{ success = $true }
$paid = Call POST "/api/payments/verify" $c @{ providerOrderId = $checkout.providerOrderId; providerPaymentId = $checkout.providerPaymentId; signature = $checkout.signature }
Write-Host "  $($paid.orderNumber): $($paid.status), payment $($paid.paymentStatus)"
$cancelled = Call POST "/api/orders/$($online.id)/cancel" $c @{ reason = "Smoke test" }
Write-Host "  After cancel: $($cancelled.status), payment $($cancelled.paymentStatus)"

Step "Admin: dashboard and order list"
$dash = Call GET "/api/admin/dashboard" $a
Write-Host "  Orders today: $($dash.ordersToday), revenue today Rs.$($dash.revenueToday), riders online: $($dash.ridersOnline)"
$list = Call GET "/api/admin/orders?search=$($order.orderNumber)" $a
if ($list.total -ne 1) { throw "Admin cannot find the order" }

Step "Admin: catalogue masters (add, edit, delete)"
$tag = Get-Random -Maximum 99999
$cat = Call POST "/api/admin/categories" $a @{ name = "Smoke Test $tag"; color = "#FFE8D6"; sortOrder = 99; isActive = $false }
$prod = Call POST "/api/admin/products" $a @{ categoryId = $cat.id; name = "Smoke Khakhra $tag"; unit = "200 g"; mrp = 80; price = 72; isActive = $true; initialStock = 7 }
$prod = Call PUT "/api/admin/products/$($prod.id)" $a @{ categoryId = $cat.id; name = "Smoke Khakhra $tag"; unit = "200 g"; mrp = 80; price = 70; isActive = $true }
$row = (Call GET "/api/store/inventory?search=Smoke%20Khakhra%20$tag" $s).items[0]
if ($row.quantity -ne 7) { throw "Starting stock was not set (got $($row.quantity))" }
Expect-Fail 409 { Call DELETE "/api/admin/categories/$($cat.id)" $a } "a category that still has products cannot be deleted"
$del = Call DELETE "/api/admin/products/$($prod.id)" $a
if (-not $del.deleted) { throw "A never-ordered product should be deleted, not hidden" }
$del = Call DELETE "/api/admin/categories/$($cat.id)" $a
if (-not $del.deleted) { throw "Empty category was not deleted" }
Expect-Fail 403 { Call DELETE "/api/admin/categories/$($cat.id)" $s } "store staff cannot delete categories"
Write-Host "  Created, edited and deleted a category and a product (starting stock 7 in each store)"

Step "Notifications: inbox, unread count, device registration"
# The order above was delivered, so the customer must have the "Delivered" notification, and the store the "New order" one.
$custNotes = (Call GET "/api/notifications?pageSize=20" $c).items
if (-not ($custNotes | Where-Object { $_.kind -eq "order.delivered" -and $_.orderId -eq $order.id })) { throw "Customer did not get the Delivered notification" }
$staffNotes = (Call GET "/api/notifications?pageSize=50" $s).items
if (-not ($staffNotes | Where-Object { $_.kind -eq "order.new" -and $_.orderId -eq $order.id })) { throw "Store staff did not get the New order notification" }
Call POST "/api/notifications/read-all" $c | Out-Null
if ((Call GET "/api/notifications/unread-count" $c).count -ne 0) { throw "read-all did not clear the unread count" }
Call PUT "/api/notifications/devices" $c @{ token = "smoke-test-device-$tag"; platform = "android" } | Out-Null
$t = Call POST "/api/notifications/test" $c
if ($t.devices -lt 1) { throw "Device token was not registered" }
Call POST "/api/notifications/devices/unregister" $c @{ token = "smoke-test-device-$tag" } | Out-Null
Write-Host "  Customer and store got their notifications; push is $(if ($t.pushEnabled) { 'ON (Firebase)' } else { 'off (logged only)' })"

Call PUT "/api/rider/status" $r @{ isOnline = $false } | Out-Null
Write-Host "`nAll checks passed." -ForegroundColor Green
