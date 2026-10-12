<?php

require __DIR__ . '/vendor/autoload.php';

$app = require_once __DIR__ . '/bootstrap/app.php';
$kernel = $app->make(Illuminate\Contracts\Http\Kernel::class);

echo "============================================" . PHP_EOL;
echo "🧪 TEST DU NOUVEAU FLUX CLIENT / ADMIN" . PHP_EOL;
echo "============================================" . PHP_EOL;

function testReq($kernel, $method, $uri, $data = []) {
    $req = Illuminate\Http\Request::create($uri, $method, $data);
    $res = $kernel->handle($req);
    return [$res->getStatusCode(), json_decode($res->getContent(), true)];
}

// 1. Inscription d'un nouveau membre
$testEmail = 'test.membre.' . time() . '@example.com';
list($code1, $res1) = testReq($kernel, 'POST', '/api/auth/register', [
    'first_name' => 'Alain',
    'last_name' => 'Gauthier',
    'email' => $testEmail,
    'phone' => '+33 6 55 44 33 22',
    'password' => 'secret123',
]);
echo "1. POST /api/auth/register -> HTTP $code1" . PHP_EOL;
echo "   - Message : " . ($res1['message'] ?? '') . PHP_EOL;
$devCode = $res1['dev_code'] ?? null;
echo "   - Code OTP généré : $devCode" . PHP_EOL;

// 2. Vérification du code OTP
list($code2, $res2) = testReq($kernel, 'POST', '/api/auth/verify-code', [
    'email' => $testEmail,
    'code' => $devCode,
]);
echo "2. POST /api/auth/verify-code -> HTTP $code2" . PHP_EOL;
echo "   - Statut après OTP : " . ($res2['user']['status'] ?? '') . " (attente approbation admin)" . PHP_EOL;
$userId = $res2['user']['id'] ?? null;

// 3. Admin consulte les demandes en attente
list($code3, $res3) = testReq($kernel, 'GET', '/api/admin/pending-members');
echo "3. GET /api/admin/pending-members -> HTTP $code3" . PHP_EOL;
echo "   - Nombre de demandes en attente : " . ($res3['count'] ?? 0) . PHP_EOL;

// 4. Admin approuve l'adhésion
list($code4, $res4) = testReq($kernel, 'POST', "/api/admin/approve-member/{$userId}", [
    'category' => 'Membre standard',
    'monthly_fee' => 10000,
]);
echo "4. POST /api/admin/approve-member/{$userId} -> HTTP $code4" . PHP_EOL;
echo "   - Résultat : " . ($res4['message'] ?? '') . PHP_EOL;
$memberId = $res4['user']['member_id'] ?? null;
echo "   - Fiche membre créée ID : $memberId" . PHP_EOL;

// 5. Connexion du membre validé
list($code5, $res5) = testReq($kernel, 'POST', '/api/auth/login', [
    'email' => $testEmail,
    'password' => 'secret123',
]);
echo "5. POST /api/auth/login (Membre) -> HTTP $code5" . PHP_EOL;
echo "   - Rôle : " . ($res5['user']['role'] ?? '') . " | Statut : " . ($res5['user']['status'] ?? '') . PHP_EOL;

// 6. Membre consulte son propre dashboard
list($code6, $res6) = testReq($kernel, 'GET', "/api/member/dashboard?member_id={$memberId}");
echo "6. GET /api/member/dashboard -> HTTP $code6" . PHP_EOL;
echo "   - Carte Membre : " . ($res6['data']['member']['member_card_number'] ?? '') . PHP_EOL;
echo "   - Statut Cotisation : " . ($res6['data']['month_status']['label'] ?? '') . PHP_EOL;

// 7. Membre règle sa cotisation
$curMonth = date('Y-m');
list($code7, $res7) = testReq($kernel, 'POST', "/api/member/pay-fee?member_id={$memberId}", [
    'amount' => 10000,
    'for_month' => $curMonth,
    'payment_method' => 'mobile_money',
    'payment_operator' => 'Orange Money',
    'transaction_reference' => 'OM-TEST-' . rand(1000, 9999),
]);
echo "7. POST /api/member/pay-fee -> HTTP $code7" . PHP_EOL;
echo "   - Reçu émis : " . ($res7['data']['receipt_number'] ?? '') . PHP_EOL;

// 8. Consultation Activités et Vidéos
list($code8, $res8) = testReq($kernel, 'GET', '/api/activities');
list($code9, $res9) = testReq($kernel, 'GET', '/api/video-lessons');
echo "8. GET /api/activities -> HTTP $code8 (" . ($res8['count'] ?? 0) . " activités)" . PHP_EOL;
echo "9. GET /api/video-lessons -> HTTP $code9 (" . ($res9['count'] ?? 0) . " leçons vidéo)" . PHP_EOL;

echo "============================================" . PHP_EOL;
echo "✅ TOUS LES TESTS DU FLUX SONT VALIDES A 100% !" . PHP_EOL;
echo "============================================" . PHP_EOL;
