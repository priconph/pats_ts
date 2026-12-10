<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class Dlabel extends Model
{
    protected $table = 'd_label';
    protected $connection = 'mysql_pats_ts_ppts';
}

