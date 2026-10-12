<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Activity;
use App\Models\Member;
use App\Models\Payment;
use App\Models\VideoLesson;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Str;

class MemberPortalController extends Controller
{
    /**
     * Résoudre le membre pour la requête
     */
    private function resolveMember(Request $request): ?Member
    {
        $user = $request->user();
        if ($user && $user->member_id) {
            return Member::find($user->member_id);
        }

        // Si l'id membre est passé directement en paramètre
        $memberId = $request->query('member_id') ?? $request->input('member_id');
        if ($memberId) {
            return Member::find($memberId);
        }

        // Si un email est transmis
        $email = $request->query('email') ?? ($user ? $user->email : null);
        if ($email) {
            return Member::where('email', $email)->first();
        }

        return null;
    }

    /**
     * Tableau de bord personnel du membre
     */
    public function dashboard(Request $request): JsonResponse
    {
        $member = $this->resolveMember($request);

        if (!$member) {
            return response()->json([
                'status' => 'error',
                'message' => 'Profil membre introuvable pour ce compte.',
            ], 404);
        }

        $currentMonth = now()->format('Y-m');
        $monthStatus = $member->current_month_status;

        // Ses 5 derniers paiements
        $recentPayments = $member->payments()->take(5)->get();

        // 2 prochaines activités
        $upcomingActivities = Activity::where('event_date', '>=', now()->toDateString())
            ->orderBy('event_date', 'asc')
            ->take(2)
            ->get();

        // 2 leçons vidéo recommandées
        $featuredLessons = VideoLesson::take(2)->get();

        return response()->json([
            'status' => 'success',
            'data' => [
                'member' => [
                    'id' => $member->id,
                    'full_name' => $member->full_name,
                    'first_name' => $member->first_name,
                    'last_name' => $member->last_name,
                    'email' => $member->email,
                    'phone' => $member->phone,
                    'category' => $member->category,
                    'monthly_fee' => (float) $member->monthly_fee,
                    'joined_date' => $member->joined_date ? $member->joined_date->format('Y-m-d') : null,
                    'member_card_number' => 'CF-' . str_pad((string) $member->id, 4, '0', STR_PAD_LEFT),
                ],
                'month_status' => $monthStatus,
                'recent_payments' => $recentPayments,
                'upcoming_activities' => $upcomingActivities,
                'featured_lessons' => $featuredLessons,
            ],
        ]);
    }

    /**
     * Historique personnel des paiements du membre
     */
    public function myPayments(Request $request): JsonResponse
    {
        $member = $this->resolveMember($request);

        if (!$member) {
            return response()->json(['status' => 'error', 'message' => 'Profil membre introuvable.'], 404);
        }

        $payments = $member->payments()->get();

        return response()->json([
            'status' => 'success',
            'total_paid' => $payments->sum('amount'),
            'count' => $payments->count(),
            'data' => $payments,
        ]);
    }

    /**
     * Enregistrement d'un paiement de cotisation par le membre lui-même
     */
    public function payMyFee(Request $request): JsonResponse
    {
        $member = $this->resolveMember($request);

        if (!$member) {
            return response()->json(['status' => 'error', 'message' => 'Profil membre introuvable.'], 404);
        }

        $validated = $request->validate([
            'amount' => 'required|numeric|min:1',
            'for_month' => 'required|string|regex:/^\d{4}-\d{2}$/',
            'payment_method' => 'required|string|max:50',
            'payment_operator' => 'nullable|string|max:50',
            'transaction_reference' => 'nullable|string|max:100',
            'notes' => 'nullable|string|max:500',
        ]);

        // Vérifier si le mois a déjà été payé
        $existing = Payment::where('member_id', $member->id)
            ->where('for_month', $validated['for_month'])
            ->where('status', 'valide')
            ->first();

        if ($existing) {
            return response()->json([
                'status' => 'error',
                'message' => "La cotisation pour le mois {$validated['for_month']} a déjà été réglée (Reçu n° {$existing->receipt_number}).",
            ], 422);
        }

        $receiptNumber = 'REC-' . str_replace('-', '', $validated['for_month']) . '-' . strtoupper(Str::random(5));

        $payment = Payment::create([
            'member_id' => $member->id,
            'receipt_number' => $receiptNumber,
            'amount' => $validated['amount'],
            'for_month' => $validated['for_month'],
            'payment_date' => now()->toDateString(),
            'payment_method' => $validated['payment_method'],
            'payment_operator' => $validated['payment_operator'] ?? null,
            'transaction_reference' => $validated['transaction_reference'] ?? null,
            'notes' => $validated['notes'] ?? 'Paiement effectué via l\'espace membre',
            'status' => 'valide',
        ]);

        return response()->json([
            'status' => 'success',
            'message' => 'Votre paiement a été validé ! Votre reçu numérique a été généré.',
            'data' => $payment->load('member'),
        ], 201);
    }
}
