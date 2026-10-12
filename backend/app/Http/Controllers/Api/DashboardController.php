<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use Illuminate\Http\Request;

use App\Models\Member;
use App\Models\Payment;
use Illuminate\Http\JsonResponse;

class DashboardController extends Controller
{
    /**
     * Statistiques globales et suivi financier mensuel
     */
    public function summary(Request $request): JsonResponse
    {
        $month = $request->input('month', now()->format('Y-m'));

        // Statistiques membres
        $totalMembers = Member::count();
        $activeMembers = Member::where('status', 'actif')->get();
        $activeMembersCount = $activeMembers->count();

        // Montant théorique attendu pour le mois (somme des cotisations des membres actifs)
        $expectedTotal = (float) $activeMembers->sum('monthly_fee');

        // Paiements du mois
        $monthPayments = Payment::where('for_month', $month)
            ->where('status', 'valide')
            ->get();

        $collectedTotal = (float) $monthPayments->sum('amount');
        $paidMembersCount = $monthPayments->pluck('member_id')->unique()->count();
        $unpaidMembersCount = max(0, $activeMembersCount - $paidMembersCount);
        $pendingAmount = max(0, $expectedTotal - $collectedTotal);

        // Répartition par mode de paiement pour le mois
        $paymentMethodsBreakdown = Payment::where('for_month', $month)
            ->where('status', 'valide')
            ->selectRaw('payment_method, SUM(amount) as total_amount, COUNT(*) as count')
            ->groupBy('payment_method')
            ->get()
            ->mapWithKeys(function ($item) {
                return [$item->payment_method => [
                    'total' => (float) $item->total_amount,
                    'count' => (int) $item->count,
                ]];
            });

        // Derniers paiements enregistrés
        $recentPayments = Payment::with('member')
            ->latest('payment_date')
            ->limit(5)
            ->get();

        // Membres en retard pour ce mois
        $paidMemberIds = $monthPayments->pluck('member_id')->toArray();
        $unpaidMembers = Member::where('status', 'actif')
            ->whereNotIn('id', $paidMemberIds)
            ->limit(10)
            ->get(['id', 'first_name', 'last_name', 'phone', 'monthly_fee', 'category']);

        return response()->json([
            'status' => 'success',
            'data' => [
                'selected_month' => $month,
                'members' => [
                    'total' => $totalMembers,
                    'active' => $activeMembersCount,
                    'paid_this_month' => $paidMembersCount,
                    'unpaid_this_month' => $unpaidMembersCount,
                ],
                'finances' => [
                    'expected' => $expectedTotal,
                    'collected' => $collectedTotal,
                    'pending' => $pendingAmount,
                    'recovery_rate' => $expectedTotal > 0 ? round(($collectedTotal / $expectedTotal) * 100, 1) : 0,
                ],
                'methods_breakdown' => $paymentMethodsBreakdown,
                'recent_payments' => $recentPayments,
                'unpaid_members' => $unpaidMembers,
            ],
        ]);
    }
}
