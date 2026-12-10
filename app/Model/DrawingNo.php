<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class DrawingNo extends Model
{
    protected $table = 'drawing_refs';
    protected $connection = 'mysql';
}
