<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class DlabelBoxes extends Model
{
    protected $table = 'd_label_boxes';
    protected $connection = 'mysql_pats_ts_ppts';
}
