<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class PPTSFinalPackingInspectionQC extends Model
{
    protected $table = 'tspts_finalpackinginspection';
    protected $connection = 'mysql_pats_ts_ppts';
}
