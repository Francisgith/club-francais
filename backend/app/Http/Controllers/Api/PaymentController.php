<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use Illuminate\Http\Request;
use App\Services\MobileMoneyGateway;
use App\Models\Member;
use App\Models\Payment;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\Log;

class PaymentController extends Controller
{
    /**
     * Liste des paiements avec filtres (mois, mode de paiement, membre, statut)
     */
    public function index(Request $request): JsonResponse
    {
        $query = Payment::with(['member', 'recordedBy'])->latest('payment_date');

        // Filtrer par membre
        if ($memberId = $request->input('member_id')) {
            $query->where('member_id', $memberId);
        }

        // Filtrer par mois (ex: '2026-09')
        if ($month = $request->input('for_month')) {
            $query->where('for_month', $month);
        }

        // Filtrer par mode de paiement (especes, mobile_money, virement, carte)
        if ($method = $request->input('payment_method')) {
            $query->where('payment_method', $method);
        }

        // Filtrer par statut
        if ($status = $request->input('status')) {
            $query->where('status', $status);
        }

        $payments = $query->paginate($request->input('per_page', 30));

        return response()->json([
            'status' => 'success',
            'data' => $payments,
        ]);
    }

    /**
     * Enregistrer un nouveau paiement de cotisation mensuelle
     */
    public function store(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'member_id' => 'required|exists:members,id',
            'amount' => 'required|numeric|min:0.01',
            'for_month' => ['required', 'string', 'regex:/^\d{4}-(0[1-9]|1[0-2])$/'],
            'payment_date' => 'required|date',
            'payment_method' => 'required|in:especes,mobile_money,virement,carte,autre',
            'payment_operator' => 'nullable|string|max:100',
            'transaction_reference' => 'nullable|string|max:100',
            'receipt_number' => 'nullable|string|unique:payments,receipt_number',
            'status' => 'nullable|in:valide,en_attente,annule',
            'notes' => 'nullable|string',
        ]);

        $member = Member::findOrFail($validated['member_id']);

        // Vérifier si un paiement validé existe déjà pour ce mois
        $existing = Payment::where('member_id', $member->id)
            ->where('for_month', $validated['for_month'])
            ->where('status', 'valide')
            ->first();

        if ($existing && ! $request->boolean('allow_duplicate', false)) {
            return response()->json([
                'status' => 'warning',
                'message' => "Un paiement a déjà été enregistré pour {$member->full_name} pour le mois de {$validated['for_month']}.",
                'existing_payment' => $existing,
            ], 409);
        }

        if (empty($validated['status'])) {
            $validated['status'] = 'valide';
        }

        if ($request->user()) {
            $validated['recorded_by'] = $request->user()->id;
        }

        $payment = Payment::create($validated);
        $payment->load(['member', 'recordedBy']);

        return response()->json([
            'status' => 'success',
            'message' => 'Paiement de la cotisation enregistré avec succès',
            'data' => $payment,
        ], 201);
    }

    /**
     * Détail d'un paiement (Reçu)
     */
    public function show(string $id): JsonResponse
    {
        $payment = Payment::with(['member', 'recordedBy'])->findOrFail($id);

        return response()->json([
            'status' => 'success',
            'data' => $payment,
        ]);
    }

    /**
     * Mise à jour d'un paiement
     */
    public function update(Request $request, string $id): JsonResponse
    {
        $payment = Payment::findOrFail($id);

        $validated = $request->validate([
            'amount' => 'sometimes|required|numeric|min:0.01',
            'for_month' => ['sometimes', 'required', 'string', 'regex:/^\d{4}-(0[1-9]|1[0-2])$/'],
            'payment_date' => 'sometimes|required|date',
            'payment_method' => 'sometimes|required|in:especes,mobile_money,virement,carte,autre',
            'payment_operator' => 'nullable|string|max:100',
            'transaction_reference' => 'nullable|string|max:100',
            'status' => 'nullable|in:valide,en_attente,annule',
            'notes' => 'nullable|string',
        ]);

        $payment->update($validated);
        $payment->load(['member', 'recordedBy']);

        return response()->json([
            'status' => 'success',
            'message' => 'Paiement mis à jour',
            'data' => $payment,
        ]);
    }

    /**
     * Supprimer ou annuler un paiement
     */
    public function destroy(string $id): JsonResponse
    {
        $payment = Payment::findOrFail($id);
        $payment->delete();

        return response()->json([
            'status' => 'success',
            'message' => 'Paiement supprimé',
        ]);
    }

    public function initiate(Request $request, MobileMoneyGateway $gateway): JsonResponse
{
    $validated = $request->validate([
        'member_id' => 'required|exists:members,id',
        'amount' => 'required|numeric|min:100',
        'for_month' => ['required', 'string', 'regex:/^\d{4}-(0[1-9]|1[0-2])$/'],
        'operator' => 'required|in:airtel_money,orange_money,yas',
        'phone' => 'required|string|max:20',
    ]);

    $member = Member::findOrFail($validated['member_id']);

    if (Payment::where('member_id', $member->id)
        ->where('for_month', $validated['for_month'])
        ->where('status', 'valide')->exists()) {
        return response()->json([
            'status' => 'warning',
            'message' => "Un paiement est déjà enregistré pour {$member->full_name} ({$validated['for_month']}).",
        ], 409);
    }

    // Évite les doubles débits si une demande est déjà en cours
    $pending = Payment::where('member_id', $member->id)
        ->where('for_month', $validated['for_month'])
        ->where('status', 'en_attente')
        ->where('created_at', '>', now()->subMinutes(5))
        ->first();

    if ($pending) {
        return response()->json([
            'status' => 'warning',
            'message' => 'Une demande de paiement est déjà en cours. Confirmez-la sur votre téléphone.',
        ], 409);
    }

    $operatorNames = ['airtel_money' => 'Airtel Money', 'orange_money' => 'Orange Money', 'yas' => 'Yas Money'];

    $payment = Payment::create([
        'member_id' => $member->id,
        'amount' => $validated['amount'],
        'for_month' => $validated['for_month'],
        'payment_date' => now()->toDateString(),
        'payment_method' => 'mobile_money',
        'payment_operator' => $operatorNames[$validated['operator']],
        'status' => 'en_attente',
        'notes' => 'Mobile Money ' . $validated['phone'],
        'recorded_by' => $request->user()?->id,
    ]);

    try {
        $result = $gateway->charge($payment, $validated['operator'], $validated['phone']);
    } catch (\Throwable $e) {
        Log::error('Mobile money: ' . $e->getMessage());
        $payment->update(['status' => 'annule']);

        return response()->json([
            'status' => 'error',
            'message' => "Le paiement n'a pas pu être lancé. Vérifiez le numéro ou réessayez plus tard.",
        ], 503);
    }

    $payment->update(['transaction_reference' => $result['reference'] ?: null]);

    return response()->json([
        'status' => 'success',
        'message' => 'Demande envoyée, confirmez sur votre téléphone',
        'redirect_url' => $result['redirect_url'] ?? null,
        'data' => $payment->load('member'),
    ], 201);
}

public function paymentStatus(string $id, MobileMoneyGateway $gateway): JsonResponse
{
    $payment = Payment::with('member')->findOrFail($id);

    if ($payment->status === 'en_attente') {
        $operatorKey = array_search($payment->payment_operator, [
            'airtel_money' => 'Airtel Money',
            'orange_money' => 'Orange Money',
            'yas' => 'Yas Money',
        ]);

        $real = $gateway->checkStatus($payment, $operatorKey ?: '');
        if ($real !== 'en_attente') {
            $payment->update(['status' => $real]);
        }
    }

    return response()->json(['status' => 'success', 'data' => $payment]);
}

public function callback(Request $request, string $operator, string $token, MobileMoneyGateway $gateway): JsonResponse
{
    if (! hash_equals((string) config('services.mobile_money.callback_token'), $token)) {
        abort(403);
    }

    $reference = $request->input('requestingOrganisationTransactionReference')
        ?? $request->input('reference');

    $payment = Payment::where('receipt_number', $reference)->first();

    if ($payment && $payment->status === 'en_attente') {
        $real = $gateway->checkStatus($payment, $operator);
        if ($real !== 'en_attente') {
            $payment->update(['status' => $real]);
        }
    }

    return response()->json(['status' => 'ok']);
}
}
