<?php

namespace App\Http\Controllers\Api;
use App\Http\Controllers\Controller;
use App\Models\VideoLesson;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class VideoLessonController extends Controller
{
    /**
     * Liste des leçons vidéo
     */
    public function index(Request $request): JsonResponse
    {
        $category = $request->query('category');
        $query = VideoLesson::orderBy('id', 'asc');

        if ($category && $category !== 'Tous') {
            $query->where('category', $category);
        }

        $lessons = $query->get();

        return response()->json([
            'status' => 'success',
            'count' => $lessons->count(),
            'data' => $lessons,
        ]);
    }

    /**
     * Voir une leçon et incrémenter le compteur de vues
     */
    public function show(int $id): JsonResponse
    {
        $lesson = VideoLesson::findOrFail($id);
        $lesson->increment('views_count');

        return response()->json([
            'status' => 'success',
            'data' => $lesson,
        ]);
    }

    /**
     * Ajouter une leçon vidéo (Admin)
     */
    public function store(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'title' => 'required|string|max:255',
            'description' => 'nullable|string',
            'category' => 'nullable|string|max:50',
            'level' => 'nullable|string|max:50',
            'video_url' => 'required|string',
            'thumbnail_url' => 'nullable|string',
            'duration' => 'nullable|string|max:20',
        ]);

        $lesson = VideoLesson::create($validated);

        return response()->json([
            'status' => 'success',
            'message' => 'Leçon vidéo ajoutée avec succès',
            'data' => $lesson,
        ], 201);
    }

    /**
     * Modifier une leçon vidéo (Admin)
     */
    public function update(Request $request, int $id): JsonResponse
    {
        $lesson = VideoLesson::findOrFail($id);

        $validated = $request->validate([
            'title' => 'sometimes|required|string|max:255',
            'description' => 'nullable|string',
            'category' => 'nullable|string|max:50',
            'level' => 'nullable|string|max:50',
            'video_url' => 'sometimes|required|string',
            'thumbnail_url' => 'nullable|string',
            'duration' => 'nullable|string|max:20',
        ]);

        $lesson->update($validated);

        return response()->json([
            'status' => 'success',
            'message' => 'Leçon vidéo modifiée avec succès',
            'data' => $lesson,
        ]);
    }

    /**
     * Supprimer une leçon vidéo (Admin)
     */
    public function destroy(int $id): JsonResponse
    {
        $lesson = VideoLesson::findOrFail($id);
        $lesson->delete();

        return response()->json([
            'status' => 'success',
            'message' => 'Leçon vidéo supprimée avec succès',
        ]);
    }
}
