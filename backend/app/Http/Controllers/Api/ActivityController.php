<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Activity;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class ActivityController extends Controller
{
    /**
     * Liste des activités du club
     */
    public function index(Request $request): JsonResponse
    {
        $category = $request->query('category');
        $query = Activity::orderBy('event_date', 'asc');

        if ($category && $category !== 'Tous') {
            $query->where('category', $category);
        }

        $activities = $query->get();

        return response()->json([
            'status' => 'success',
            'count' => $activities->count(),
            'data' => $activities,
        ]);
    }

    /**
     * Détails d'une activité
     */
    public function show(int $id): JsonResponse
    {
        $activity = Activity::findOrFail($id);

        return response()->json([
            'status' => 'success',
            'data' => $activity,
        ]);
    }

    /**
     * Création d'une activité (Admin)
     */
    public function store(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'title' => 'required|string|max:255',
            'description' => 'required|string',
            'event_date' => 'required|date',
            'time' => 'nullable|string',
            'location' => 'required|string|max:255',
            'category' => 'nullable|string|max:50',
            'image_url' => 'nullable|string',
            'capacity' => 'nullable|integer',
        ]);

        $activity = Activity::create($validated);

        return response()->json([
            'status' => 'success',
            'message' => 'Activité ajoutée avec succès',
            'data' => $activity,
        ], 201);
    }
}
