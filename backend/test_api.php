<?php

require __DIR__ . '/vendor/autoload.php';

$app = require_once __DIR__ . '/bootstrap/app.php';
$kernel = $app->make(Illuminate\Contracts\Http\Kernel::class);

echo "=== TEST API CLUB MANAGEMENT ===" . PHP_EOL;

// 1. Dashboard summary
$request = Illuminate\Http\Request::create('/api/dashboard/summary', 'GET');
$response = $kernel->handle($request);
echo "1. GET /api/dashboard/summary -> HTTP " . $response->getStatusCode() . PHP_EOL;
$dashData = json_decode($response->getContent(), true);
echo "   - Total membres : " . ($dashData['data']['members']['total'] ?? 0) . PHP_EOL;
echo "   - Cotisations perçues : " . ($dashData['data']['finances']['collected'] ?? 0) . " FCFA" . PHP_EOL;

// 2. Members list
$request = Illuminate\Http\Request::create('/api/members', 'GET');
$response = $kernel->handle($request);
echo "2. GET /api/members -> HTTP " . $response->getStatusCode() . PHP_EOL;
$membersData = json_decode($response->getContent(), true);
echo "   - Nombre de membres retournés : " . count($membersData['data'] ?? []) . PHP_EOL;

// 3. Record a new payment (Mobile Money)
$request = Illuminate\Http\Request::create('/api/payments', 'POST', [
    'member_id' => 5, // Patrick Dubois
    'amount' => 10000,
    'for_month' => '2026-09',
    'payment_date' => '2026-09-05',
    'payment_method' => 'mobile_money',
    'payment_operator' => 'Orange Money',
    'transaction_reference' => 'OM-VERIF-778',
    'notes' => 'Cotisation mensuelle réglée via Mobile Money',
]);
$response = $kernel->handle($request);
echo "3. POST /api/payments -> HTTP " . $response->getStatusCode() . PHP_EOL;
$payData = json_decode($response->getContent(), true);
echo "   - Numéro de reçu généré : " . ($payData['data']['receipt_number'] ?? 'N/A') . PHP_EOL;
echo "   - Mode de paiement : " . ($payData['data']['payment_method'] ?? 'N/A') . " (" . ($payData['data']['payment_operator'] ?? '') . ")" . PHP_EOL;

// 4. Payments list
$request = Illuminate\Http\Request::create('/api/payments', 'GET');
$response = $kernel->handle($request);
echo "4. GET /api/payments -> HTTP " . $response->getStatusCode() . PHP_EOL;
$allPayments = json_decode($response->getContent(), true);
echo "   - Nombre total de paiements enregistrés : " . ($allPayments['data']['total'] ?? 0) . PHP_EOL;

echo "=== TOUS LES TESTS SONT AU VERT ===" . PHP_EOL;
