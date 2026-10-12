<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class Activity extends Model
{
    use HasFactory;

    protected $fillable = [
        'title',
        'description',
        'event_date',
        'time',
        'location',
        'category',
        'image_url',
        'capacity',
        'status',
    ];

    protected $casts = [
        'event_date' => 'date',
        'capacity' => 'integer',
    ];
}
