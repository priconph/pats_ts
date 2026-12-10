<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class DEAnalysis extends Model
{
    protected $table = 'de_analyses';
    protected $connection = 'mysql';
}
