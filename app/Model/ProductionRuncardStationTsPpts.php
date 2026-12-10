<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class ProductionRuncardStationTsPpts extends Model
{
    protected $table = 'production_runcard_stations';
    protected $connection = 'mysql_pats_ts_ppts';
}
