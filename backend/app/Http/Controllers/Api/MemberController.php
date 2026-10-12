<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use Illuminate\Http\Request;

use App\Models\Member;
use Illuminate\Http\JsonResponse;

class MemberController extends Controller
{
    /**
     * Liste des membres avec recherche et filtrage par statut
     */
    public function index(Request $request): JsonResponse
    {
        $query = Member::query();

        // Recherche par nom, prénom, téléphone ou email
        if ($search = $request->input('search')) {
            $query->where(function ($q) use ($search) {
                $q->where('first_name', 'like', "%{$search}%")
                  ->orWhere('last_name', 'like', "%{$search}%")
                  ->orWhere('phone', 'like', "%{$search}%")
                  ->orWhere('email', 'like', "%{$search}%");
            });
        }

        // Filtre par statut d'activité (actif / inactif / suspendu)
        if ($status = $request->input('status')) {
            $query->where('status', $status);
        }

        // Filtre par catégorie
        if ($category = $request->input('category')) {
            $query->where('category', $category);
        }

        $members = $query->with(['payments' => function ($q) {
            $q->latest('payment_date')->limit(5);
        }])->latest()->get();

        // Filtre par statut de paiement pour un mois donné si demandé
        $month = $request->input('month', now()->format('Y-m'));
        if ($paymentFilter = $request->input('payment_status')) {
            $members = $members->filter(function ($member) use ($month, $paymentFilter) {
                $hasPaid = $member->payments->contains(function ($p) use ($month) {
                    return $p->for_month === $month && $p->status === 'valide';
                });

                return $paymentFilter === 'paye' ? $hasPaid : !$hasPaid;
            })->values();
        }

        return response()->json([
            'status' => 'success',
            'total' => $members->count(),
            'data' => $members,
        ]);
    }

    /**
     * Ajouter un nouveau membre
     */
    public function store(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'first_name' => 'required|string|max:100',
            'last_name' => 'required|string|max:100',
            'email' => 'nullable|email|max:150',
            'phone' => 'required|string|max:30',
            'category' => 'nullable|string|max:50',
            'monthly_fee' => 'required|numeric|min:0',
            'joined_date' => 'nullable|date',
            'status' => 'nullable|in:actif,inactif,suspendu',
            'address' => 'nullable|string|max:255',
            'notes' => 'nullable|string',
        ]);

        if (empty($validated['joined_date'])) {
            $validated['joined_date'] = now()->toDateString();
        }

        $member = Member::create($validated);

        return response()->json([
            'status' => 'success',
            'message' => 'Membre ajouté avec succès',
            'data' => $member,
        ], 201);
    }

    /**
     * Détails d'un membre avec historique complet de ses paiements
     */
    public function show(string $id): JsonResponse
    {
        $member = Member::with(['payments' => function ($q) {
            $q->orderBy('payment_date', 'desc');
        }])->findOrFail($id);

        $totalPaid = $member->payments()->where('status', 'valide')->sum('amount');
        $totalPayments = $member->payments()->where('status', 'valide')->count();

        return response()->json([
            'status' => 'success',
            'data' => [
                'member' => $member,
                'stats' => [
                    'total_paid' => (float) $totalPaid,
                    'total_payments_count' => $totalPayments,
                    'latest_payment' => $member->payments->first(),
                ],
            ],
        ]);
    }

    /**
     * Mettre à jour les informations d'un membre
     */
    public function update(Request $request, string $id): JsonResponse
    {
        $member = Member::findOrFail($id);

        $validated = $request->validate([
            'first_name' => 'sometimes|required|string|max:100',
            'last_name' => 'sometimes|required|string|max:100',
            'email' => 'nullable|email|max:150',
            'phone' => 'sometimes|required|string|max:30',
            'category' => 'nullable|string|max:50',
            'monthly_fee' => 'sometimes|required|numeric|min:0',
            'joined_date' => 'nullable|date',
            'status' => 'nullable|in:actif,inactif,suspendu',
            'address' => 'nullable|string|max:255',
            'notes' => 'nullable|string',
        ]);

        $member->update($validated);

        return response()->json([
            'status' => 'success',
            'message' => 'Informations du membre mises à jour',
            'data' => $member,
        ]);
    }

    /**
     * Supprimer un membre
     */
    public function destroy(string $id): JsonResponse
    {
        $member = Member::findOrFail($id);
        $member->delete();

        return response()->json([
            'status' => 'success',
            'message' => 'Membre supprimé avec succès',
        ]);
    }
}
