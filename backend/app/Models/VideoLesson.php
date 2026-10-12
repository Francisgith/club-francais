<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class VideoLesson extends Model
{
    use HasFactory;

    protected $fillable = [
        'title',
        'description',
        'category',
        'level',
        'video_url',
        'thumbnail_url',
        'duration',
        'views_count',
    ];

    protected $casts = [
        'views_count' => 'integer',
    ];
}
