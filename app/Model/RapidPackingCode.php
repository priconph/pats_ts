<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class RapidPackingCode extends Model
{
    //
    protected $table = 't_series';
    protected $connection = 'mysql_rapid_cnpts';
}
