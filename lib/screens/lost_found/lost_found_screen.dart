import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/lost_found_models.dart';
import 'package:tarumt_portal_1/screens/lost_found/lost_found_chat_screen.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/firebase_realtime_service.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';
import 'package:tarumt_portal_1/widgets/safe_image_widget.dart';

const String kLostPlaceholderImageBase64 =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAZAAAAEECAIAAACJKvXOAAAZ1UlEQVR42u3daXyU1aHH8TOT2ZKZZJKZ7AlrKJussoWyCoIsjdQaLbVyFbjX2loq1VapfeHFK6JcKyBeQYqUVj6ogLUFo8iNCCEYJCZBdgiLCWRfJ8lsme2+GI2TJ5NkMom3GH7fDy/MkyfnGc9M/jnnPOc5R+YuLhYA8H0gpwoAEFgAQGABILAAgMACAAILAIEFADcnRXvfcB89Su0A+Ne0pKZNo4UFgC4hAPxru4Sdts0AoGd1OhJFCwsAXUIAILAAEFgAQGABAIEFgMACAAILAAgsAAQWABBYAEBgASCwAIDAAgACCwCBBQAEFgAQWAAILAAgsACAwAJAYAEAgQUABBYAAgsACCwAILAAEFgAQGABILCoAgAEFgAQWAAILAAgsACAwAJAYAEAgQUABBYAAgsACCwAILAAEFgAQGABAIEFgMACAAILAAgsAAQWABBYAEBgASCwAIDAAgACCwCBBQAEFgAQWAAILAAgsAAQWABAYAEAgQWAwAIAAgsACCwABBYAEFgAQGABILAAgMACAAILAIEFAAQWABBYAAgsACCwAIDAAkBgAQCBBQDtUVAFNxW31fpVWprvkX7vvRei1/8/XNrjctlOnbKdPm2/dMlZXu6sqfHYbMLjkWu1cp1O2bevOiVFM2KEZuxYWUhIT13UVVdnyc21nTnjKCpylJe7zWaP3S5Tq+VhYYqYGGVSkmb4cM3Ysap+/QIprez3v7cWFHwXlRMSFdVvzx4+nwQW/vWc5eWmvXubDh1yNTT4yRSTyWUyOUpKLDk5QoiQiAjtjBn6++5TJiZ256LW/Pz63but+fnC7ZZGp83mstlctbX2ixebDh0SQqgGDoxYtCj8rrtkCj6xBBZu2QZdU1Pdjh2mffvapka7baKGhob9+xsyMsLnzDE88kgQrT9ndXX1K69YTpwI/Eear16tXr/e9O67Mb//vWbkSN44wRgWbjW2s2dv/Md/mP7xj8DTyifq3I0ff3xj2TJzdnaXfq752rWSX/2qS2nVwlFaWvrEEw379/Pe0cLCraUpM7Pqv//b43K1+RMm1wwbFjp2rCI2Vh4ZKVepXE1NzvJy+8WL1rw8t8Ui6S1W/Od/GpYti3zggYBaZ7W1ZatWuWprJcdlGo1qwABVnz7y8HC5RuNubnabzY7r15uvXJFcUXg81Rs3yjUa3Zw5bcvXzZ0bSPur7m9/8/1Sf++9cq22kz/sGg2fGQIL/xqNBw5U/elPwuPxPRgSEaG///6IH/1IrtP5/SmP3W4+erRu507HjRu+x2u3b3dbLIZ///dOr1u9YYOrpsb3iGrgwKglS8ImTZKpVH7vA1iOH69/5x37+fO+x6s2bFAPG6ZMTpacH+4vxToPrPR0RUwMnwq6hLgZWQsKqtevl6RVxN1399m5M3Lx4vbSSgghU6t1d97ZZ/t2w7JlkhuF9e+803jwYCc90HPnzJ991uqiixYlb9minTbNb1oJIWQhIdopU5JefTXqoYck0Vnzxhu8lQQWejmXyVS5dq1vT1CmVseuWhX9m9/Iw8IC+8jIIx94IP6ll2Ste0nV69c3FxV11Kz78EPfL8N++MPoFSuEPIBPoEwWtWSJ/v77fY9ZcnIc16/zhhJY6M1qt2zxHUKSKRTxzz2nu/POrpYTOmZMwgsv+LazPA5HzWuvdTyPwfdLYwBdSF+Ghx9WxMf7Hmn65BPeUAILvVbztWuNmZmtUmDZstBx44IrTTNqVNTy5ZLOpvnYMb8nexwOZ2Vly5chBoOyb98uXU6mUkX86EetLnfqFO8pgYVey7R7t+/QlapfP/1993WnwMj77lP179/qEnv3inZm8Lf62KnVQVxOO2WK75eODnugILAgvtdzRJuOHGkVNz//uZDJulWoTBa1bJnvAdvp081Xrvj5nIWF+V7LWVnpbmzs6tWUycny8PAQo1E1YEDomDGaMWMktw4gmNaA3sHy+eee5uZvE0Sr1U6d2v1itampiuhoZ3V1yxFzVpYqJUWabAqFql+/5q++apmvUL93r2Hp0q7mY//33+etpIWFWyCwWk8uDx03rr3JBF38BMm1d9whSUa/J4a17tDV79rV8M9/0kQCgQU/7BcutAqs0aN7quTQMWNaXejKFbfZ3PY0/aJFrWZCeDzVmzaV/PKXjQcO+D0fILBuUW6LxVFa6nukba8taJrbbhOtn55xFBe3PS3EYDD+4hfSGL18uerll4vuvbfs6adNu3fbL10K5sFGCMaw0Is4KyoknS9lUlKP/dHT6UL0epfJ1HKkuahIPWxY2zMj0tKcZWX1u3dLjnucTmtenjUvTwghDw1VDx2qGTFCM2KE5rbbZDzEBwLrlgusqirJwFNIZGRPfozi4nwDy1Vf396ZhkceUSQl1bz+usdub28ChLWgwLsOn0yhUA8dGjp+vHby5B5sEoLAws3eJexgkkH3SdpB0iUWJO2shQvDJkyo/ctfzJ9+6nE6OzjT43TazpyxnTlTt2OHMikpfP78iLvvDvQRIgjGsPD9JGnO9Mz9wfYngnpstk7+TsbGxj79dN9du4yPPqoeNiyQ9HSUlNRu21b8859zb5EWFno5meQZ47bLYPVoCy7AQAwxGPTp6fr0dJfJZM3Ls548afvyS0dJSUcXamys3rTJ/Nlncc8+S1OLwEIvDazWC9S5GhuFx9ODvULJYvCdrocnTS69Xjdrlm7WLO8if9ZTp2ynTllPnvR7t1EIYc3LK/vd7xJfeYUheQILvVBIRIRkgWO32dzB0ldBPPcjCaDgX6rBoJs5UzdzphDCVVNjyc01Hz1qyc2VTHewX7pUtWFD7KpVvLmCMSz0Mm23yfJdO6G7adXYKLkt2NWVGNoNL6MxfN68+DVr+u7cGT5/vqRJ2JSZaTt3jjeXwEKve5vDwxXR0aL1U8o9Vbjt3DnJKHiA2wh2oSMQGxvz5JNxzz4r2ear4R//4M0lsNALaVo/i9ODi0nZzpyRpJU8PPy7+F/QTp0qWSvZkpvLOysYw0LvE5aa6rtEpzUvz221ykNDu1uux2POypJcSHJK0+HD5sOHXXV1rvp6l8kUvWKFbvbs4K6mv+eeup07W2ZpuBsbnVVVbCFBCwu9LrAmTfKdB+BuamrMyOh+seZjxyQTEdquWuMsLTVnZ9vOnnWUlLibmiQtMtHFGaqqAQNE6xE03lwCC73unQ4LC5871/eI6b332ns+JvDmVf277/oeUA8Z0vYpQslzi9aTJ7tzTcmGPbKgFi8FgYWbXcS99/oOWjurqqpffbU7Bdbt2iXZMVCfnt72NM2IEb5fOq5fb2/pdxHAjtPNPpOzZCEhkpsJILDQSygTEvQ/+YnvkcaPP5bsvhU465df1v31r62aV8OGeedPiTazEzTDh7dKuh07PA5HEBdtysry7QOqBg+mhUVgodeKfPBBRVyc75Gq9etNXV932JKTU/7MM76TOWUhITErV7Y3ez5i0SLRev+eyjVruppZrtra2i1bRNe3egaBhe/rSFbc6tWtWiUeT83//E/1xo0BLvvpcTrr33mn/NlnJeNfhl/+soMVYHSzZqkHD/Y9Ys7OLl2xwn7pUoCv3F5YWLpype/i8YroaMmoHAgs9DbqQYNi//AH6QzM/fuvL1lieu+9DmLL09zcdOjQjaVLa7dtkzwoE/HjH+t//GPR4f4RMU89JXn0z375csmvflX+xz+as7PbG/73OBzWgoLKtWtLHntMsmiq8de/5llCwTws3FRM774b3K+lPj29vfUMtFOnxj33XMXq1b4x4WpoqNm8uXbrVs3IkZoxYxRGY0hUlJDLXXV1rro629mz1vx8v7ES+cADgex/o+rfP3bVqsrnn5esgWX5/HPL55/LFApVSooyOTnEYJCrVG6r1dXQ4Kqqsl244P+iP/1pj+z6AwILPantgsIBCp8/v4MFWMImTkx69dXKtWtbtt5q2YDLevJkgDMP5OHh0Y89FvhO99qpU+NWr65cs6btCn8ep9N+8aL94sVAyolcvNjQxZ3uQZcQ32+qlJSkzZujliwJZmEpuVw3Z06fv/wl8LRqmb+avG1b2IQJQf6BjY6Of/550ooWFm5FMqUy6qGHIu65p+G99xo/+cRZXi4CWLtKe8cdkenpivj4oJ9kjl+71nb2rOnvf7ccPx7g5FVlcnJEWlpEWlqPL5cKAgvi+7VaVtTSpVFLl9ovXLCePGkvLHQUFblMJrfZLNxuuVYrDw9X9eunSkkJHTNGM2KEkMt7ZHMwzW23ua1W26lT9vPnm69dc1ZUOGtqPDab226XyeWy0FCF0ahMTlYPHRp6++2Sm4y4Rf/EuttZ1NF99OjXbf9p06gmAP8POo0dxrAACAbdAYDAAkBgAQCBBQAEFgACCwAILAAgsAAIHs2BEF+99Vbh5s36ESMmbNkia/1Iisflypw2LWLo0Enbt/seb7p8uXjPntq8PHt1tUKrDUtOjr/rrsT580M621PLcuPGsfvvjxw1asI362pe3rr12o4dQoiU5csHLl/e9kcurF9/fc8eIcSU3bvDkpMl381/4oma48ejJ08e+6c/tXdRW3l5SUZGdXa2taLCZbGojUbDuHF90tPDWz8Kc33v3guvvNLux0inu+PgQb/fKtq169Jrr4nWu0gotFpdSkpSWlrCvHkdlC9Xq1WRkZEjRw54+GHdwIGS7wZSz/krV9acODHmpZdi/M2c9rjdWWlpLpttxgcf2GtqJJUvfeUyWYharTIaDePG9Vu8WNu/f1crJ/ACQWB1i+nMmRt//3sffzssSFzdvv3q9u2ykBDjxIlxs2Y5m5rqTp688PLLRbt2jVm3ru1vXYAqjxzxE1geT9WRI+39SHNNTe2JE8rw8JrPP7dVVmpiY9ueU3bgwLmXXnI3N0eOHJkwd65cpTIXFZV9/HHphx8OevTR/g8+KDk/NCFB4++Z506zODQpqeUFeNxuZ0NDXUFBXUGBubh40COPtJxmGD8+0mfDV0dDg+n06fLMzKpjxyZu26bz2eArwHpOXLCg5sSJ8k8+8RtYtSdONNfVJS5Y0MHr//aVu91Oq9Vy/XrJvn1lBw6M+q//kpQZYOUEXiAIrOBd3rIlZvp0v7/23zbHdu68sm1bxNCho55/PjQxsSVWSj/88Py6dbmPPjp5586OS/BLEx/fePmytbT02zK9MXrunK2yUqnXO0wmP2F08KDH7R6wdOmlV18tzcgY2GaNvcqsrDPPPReakDBqzZqIoUNbjltLSvKffLLw9dcjhgwxtF4HJjEtbeDDDwdRe33T0/v+9Ke+R+oKCvJ/+9uv/va35EWLNN8sM2+cMKH/kiWSUL60aVPRO+9c+fOfR7/wQlfrOXbGDEVYWNXRo267Xd5mu4qygwe9oRb4K/e4XEVvv124efPpZ59N/etfw/r06WrlBF4gGMMKUvjgwU6L5cLLL3dwjrWs7PIbb2ji4m7fuLFVsshkiQsXDnniCWdTU8cltCd2xgxvI0tyvOLQIaVeHzlqlN+fKv3oI1VkZN/0dKVeX/rBB8Lj8f2u02I5v26dLCRkzLp1vmnlbQKMXL1ayGRXd+z47qo0auzYuNmzPW537RdfiA7XVh64bJkQoi4vL4h6lqvVcbNmuazW6pwcScFuu70qKys0ISFq7FjRlV0R+z/44IAlS1w2W4/UT48XSGBB9Fu8WJeSUpWdXeGz27vEjfff97hc/X72M2V4eNvvJqWlhfXpU3XsmK2iosu/26NHq6KiqlrvCO+NsNjp0yUbi7aM7zRdvmyYOFGmUMTOmGEtK6vJzfU9oerIkeba2qS0NJ2/nSMihgwxTpigDA/3tF67vWepjUYhhKOzrZsVWq1cqXR/s7ByV+s5YcECIUR5ZqbkzKrsbKfFkjB/fns7/XRgwEMPhWg0lYcPS5Z7DlqPF0hg3dJkCsXwP/xBJpdfWL++vV8wb0shOjXVfwlyecy0acLjqcrODmJ5z5hp0+pPn26uq2s51nDxorW0NO6OO9prXgkh4mfPFkLE33mnEKJk/35J2AkhYv1tI+h1+4YNo198USb/Dj8h9adPCyHa3iuQqMnNdTscLcNSXa3nqNGjQxMTqz/7zGW1SvuDMlnH/cH2hISG6ocPd1mtjYWFPVIVPV4gY1i3Ov3w4X3S04t37y7ctGn4M8+0PcFcVCSTyzsYg9D26yeEsLbe+iVAcTNnluzbV3X0aNLdd3+dOJ9+qgwPN4wff2PfPtHm5lfZwYMKnc6YmiqEiLr9dpXRWJWV5aivV0ZGim/uSAoh/N8E8HiEEB6PRwghk8l8GyBXtm69snVr258YvmpVywvrlMflspaWFu/eXf/ll+roaOPEie2c53E0Ntbm5V1cv14I4e0YBlPPMlnCvHlXt2+vOnYs/psFnR2NjTXHj3uzLLjPgyYhQQhh99l2rJuV07ZAEFjdMugXv6g8cqTkgw/i580z3H67JCNcVqtCp+ugf6GMiBBCNNfXB3Fpw/jxCp2u8siRlo9+xeHDMdOnS3br+vbmV01N4sKFcqXS2+iInzWreM+e0gMH+i1e7D3H21iT9Kq+eOyxuoIC3yOjX3wxdvr0Tm+EqTvbL/7ixo0XN25s29cbuXq13GfJ48LNmws3b5bWm14//JlnoidPDrqeE+fPv7p9e0VmZktgVX76qdvhSFy4MPi+iVLpHQrsfuW0VyAIrO6224c99VTBk0+ef/HFyTt3+g4eyeRyRViYu8Plyb1dEtU3bZyu9kljpkypOHTIabEowsKarl61FBcP+c1vOuoP+mwPET93bvGePSX797cEllKvb66rczQ2qn3unYX/4AfC516hrbJSUnLQdwl9pzXIlUplRETEsGEJd92lMhgkueyd1uAym8szM+3V1cn33DNk5UrvL3PQ9RyalBQ5alR1To7TbFZotd7+YIhGE9tOhzoQ3mRR+OzfEXTltFcgCKzuip48OX7OnPL//d8rb77pO4HI+1vRWFhoKy/XtLM7Q9O1a945CsFdOnbmzLKPP67JyYmbPbvi008VOp3B394zToulMitLCJH/299KO63XrpnOnNGPGOFtDpi/+spy44bv3/8hK1e2/PelTZuK3n67p+qt7bQGv3ynNQxcvjz/8cdvvP++ymBI8ZmDFlw9Jy5YUH/qVNXRownz5tmrqupPnoyfO7c76WC9caOlH9cjerxAwaA7vL/VyoiIol27JOOjMdOneyc3tfeDVdnZQiaLCXb7z+jU1BCNxjtYXnn4cMyUKS3tDtF6roPbbjeMHz9w+XLff965ESXfDHh9/WoPH755/5ZqtaPWrFHodFfffNP3dQZXz3GzZslVKu+9wvLMTI/b3Z3+oKOhobGwUBEW5juXtTt6vEACC19TRUUNXrHC43Kde/FF3+NJCxeGaDTX3nrL7yhVaUaG+do148SJocH+CZWr1cbU1OqcHPO1a01XrsTNmuX3tLKPPhJCDHr00ZTly33/Dfvd72Ryefknn3i7HvGzZysjI2/885/m1hup3lQ0cXGDV6wQQpxbt65lcmxw9azQ6WKnT6/NzXVaLBWHDmni4iSjkF1S9PbbbocjbvZsv3NKboYCCSz49C8WLjRMmNB46ZJkPvoPHnusuaYm//HHJbcCyw4cOL9unUKrHf700925btzMmU6z+cKGDYqwMKO/+/q28vK6kyfDkpP1w4dLc9ZoNE6a5LJaKzIzvb/Atz3zjNtuz3v88dr8fNH6Ll5pRkZpRsbNUNVJaWlRY8c66utbnsILup4T5s93OxylGRmmc+cSg5p+JYRwOxzF77771VtvhYSGtn144GYokDEs+DH8qac+e/BByehvn3vvFW73xY0bP/vZz4ypqdr+/d02W21BQdPly6EJCaNeeCHoAayve4VTpsiVytrc3Pg5c/z2B0sPHBAeT/ycOX5/PGH+/OqcnJJ9+7y3GmOmTh29du3ZNWvyfv3r8EGD9CNHKnQ6W0VFbW5uc12dXK0euHy5997ct+Xv31/begJqi8ErVkhmzPeUYU8/fXzJktKMjMQFC7yz0oOrZ+OkSWqj8crWrcLjSQh4+lXx3r1fdz89HqfFYikudtlscpVq5HPPSa4SYOUEXiAIrB4TmpSUsnx54euvS473ue8+46RJxXv21Obn137xhVyt1vbpM/SJJxIWLOj+DSCFVmsYP746J6e9+aLlBw547wn6/W7s9OkKnc507lzTlSveCe6xM2ZEjhpV9tFHlUeOVGZlOUwmZUSEbtCg6NTUxAULlHq9aPP4kbWszG/hzs4mrAdN27dv/3/7t6tvvnn+pZdS33rLm9RB1LNMLo+/666iXbsiR4/udLaq791Sa0lJS688ND7eMG5c38WL25YQYOUEXiDYSBWAYCNVABAMugMAgQWAwAIAAgsAgQUABBYAEFgACCwAILAAgMACQGABAIEFAAQWAAILAAgsACCwABBYAEBgAQCBBYDAAgACCwAILAAEFgAQWABAYAEgsACAwAIAAgsAgQUABBYAEFgACCwAILAAEFgAQGABAIEFgMACAAILAAgsAAQWABBYAEBgASCwAIDAAgACCwCBBQAEFgAQWAAILAAgsACAwAJAYAEAgQUABBYAAgsACCwAILAAEFgAQGABAIEFgMACAAILAIEFAAQWABBYAAgsACCwAIDAAkBgAQCBBQAEFgACCwAILAAgsAAQWABAYAEAgQWAwAIAAgsACCwABBYAEFgAQGABILAAgMACAAILAIEFAAQWABBYAAgsACCwABBYAEBgAUAPUnR6hvvoUaoJAC0sACCwAPRGMndxMbUAgBYWABBYAAgsACCwAIDAAkBgAQCBBQDB+z/avF6b+QuUHQAAAABJRU5ErkJggg==';

class LostFoundNotificationItem {
  final String id;
  final String title;
  final String message;
  final DateTime time;
  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final LostItem? targetItem;
  final LostItem? otherItem;
  final String? matchId;
  final bool isRead;

  LostFoundNotificationItem({
    required this.id,
    required this.title,
    required this.message,
    required this.time,
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    this.targetItem,
    this.otherItem,
    this.matchId,
    required this.isRead,
  });
}

class UserMatchConversation {
  final String matchId;
  final LostItem myItem;
  final LostItem? otherItem;
  final String status;
  final bool isClosed;

  UserMatchConversation({
    required this.matchId,
    required this.myItem,
    required this.otherItem,
    required this.status,
    required this.isClosed,
  });
}

class LostFoundScreen extends StatefulWidget {
  final AppUser user;
  final PortalTheme theme;
  final List<LostItem>? items;
  final Function(List<LostItem>)? onUpdateItems;

  const LostFoundScreen({
    super.key,
    required this.user,
    required this.theme,
    this.items,
    this.onUpdateItems,
  });

  @override
  State<LostFoundScreen> createState() => _LostFoundScreenState();
}

class _LostFoundScreenState extends State<LostFoundScreen> {
  String _viewMode = 'list'; // 'list', 'report', 'match', 'detail'
  LostItem? _selectedItem;
  String _filterType = 'all'; // 'all', 'lost', 'found'
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  // Filters: My Posts scope, status dropdown, category chips
  bool _showOnlyMyPosts = false;
  String _selectedStatusFilter = 'all';
  String _selectedCategoryFilter = 'all';

  // Notifications State (Per-user static memory + local device JSON persistence)
  static final Map<String, Set<String>> _readNotifIdsByUser = {};
  Set<String> get _readNotifIds => _readNotifIdsByUser.putIfAbsent(widget.user.id, () => <String>{});
  StreamSubscription? _notifSubscription;
  StreamSubscription? _chatSubscription;
  StreamSubscription? _matchesSubscription;
  List<LostFoundChatMessage> _incomingChatMessages = [];
  int _postUpdatesFetchLimit = 5;

  // Report Form Controllers
  LostItemType _reportType = LostItemType.lost;
  String _reportCategory = kLostCategories.first;
  final TextEditingController _reportTitleController = TextEditingController();
  final TextEditingController _reportLocationController = TextEditingController();
  final TextEditingController _reportDateController = TextEditingController();
  final TextEditingController _reportContactController = TextEditingController();
  final TextEditingController _reportDescController = TextEditingController();

  // Image Upload State (Single device image or No Image toggle for Lost posts)
  final ImagePicker _picker = ImagePicker();
  String? _selectedImageBase64;
  String? _selectedImageName;
  bool _noImageForLost = false;

  // Live DB State
  List<LostItem> _dbItems = [];
  List<Map<String, dynamic>> _userMatchRecords = [];
  bool _isLoading = true;
  bool _isSubmitting = false;

  // AI Matching State
  LostItem? _newSavedItem;
  List<AiMatchResult> _aiMatchResults = [];

  @override
  void initState() {
    super.initState();
    _loadReadNotifIds();
    // Pre-populate date with today's date
    _reportDateController.text = DateTime.now().toIso8601String().split('T').first;
    // Pre-populate contact with user's institutional email (auto-filled and locked)
    final userEmail = (widget.user.email != null && widget.user.email!.isNotEmpty)
        ? widget.user.email!
        : (widget.user.id.contains('@') ? widget.user.id : '${widget.user.id}@student.tarc.edu.my');
    _reportContactController.text = userEmail;

    // Attach listeners so Submit button enables/disables in real-time
    _reportTitleController.addListener(_onFormFieldChanged);
    _reportLocationController.addListener(_onFormFieldChanged);
    _reportDateController.addListener(_onFormFieldChanged);
    _reportContactController.addListener(_onFormFieldChanged);
    _reportDescController.addListener(_onFormFieldChanged);

    _listenToNotifications();
    _fetchItems();
  }

  void _listenToNotifications() {
    _notifSubscription?.cancel();
    _notifSubscription = FirebaseRealtimeService.streamNotifications(widget.user.id).listen((_) {
      if (mounted) setState(() {});
    });

    // 1. Real-time stream of incoming chat messages (initially only current 5 messages; reads more only on scroll down)
    _chatSubscription?.cancel();
    _chatSubscription = FirebaseFirestore.instance
        .collection('lost_found_chats')
        .limit(_postUpdatesFetchLimit)
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      final Map<String, LostFoundChatMessage> map = {
        for (final m in _incomingChatMessages) m.id: m,
      };
      for (final doc in snapshot.docs) {
        try {
          final msg = LostFoundChatMessage.fromFirestore(doc.data(), doc.id);
          map[msg.id] = msg;
        } catch (_) {}
      }
      setState(() {
        _incomingChatMessages = map.values.toList();
      });
    }, onError: (err) {
      debugPrint('Firestore lost_found_chats listener notice: $err');
    });

    // 2. Real-time stream of `lost_found_matches` (initially only current 5)
    _matchesSubscription?.cancel();
    _matchesSubscription = FirebaseFirestore.instance
        .collection('lost_found_matches')
        .limit(_postUpdatesFetchLimit)
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      final Map<String, LostFoundChatMessage> map = {
        for (final m in _incomingChatMessages) m.id: m,
      };
      bool changed = false;
      for (final doc in snapshot.docs) {
        try {
          final data = doc.data();
          final arr = data['messages'] as List<dynamic>?;
          if (arr != null) {
            for (final item in arr) {
              if (item is Map) {
                final m = LostFoundChatMessage.fromFirestore(
                  Map<String, dynamic>.from(item),
                  item['id']?.toString() ?? '',
                );
                if (!map.containsKey(m.id)) {
                  map[m.id] = m;
                  changed = true;
                }
              }
            }
          }
        } catch (_) {}
      }
      if (changed) {
        setState(() {
          _incomingChatMessages = map.values.toList();
        });
      }
    }, onError: (_) {});
  }

  /// Only read more messages from Firestore when the user scrolls down in Post Updates
  Future<void> _loadMorePostUpdatesFromFirestore(int targetLimit) async {
    if (targetLimit <= _postUpdatesFetchLimit) return;
    _postUpdatesFetchLimit = targetLimit;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('lost_found_chats')
          .limit(_postUpdatesFetchLimit)
          .get();
      if (!mounted) return;
      final Map<String, LostFoundChatMessage> map = {
        for (final m in _incomingChatMessages) m.id: m,
      };
      for (final doc in snap.docs) {
        try {
          final msg = LostFoundChatMessage.fromFirestore(doc.data(), doc.id);
          map[msg.id] = msg;
        } catch (_) {}
      }
      setState(() {
        _incomingChatMessages = map.values.toList();
      });
    } catch (_) {}
  }

  Future<void> _loadReadNotifIds() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/lf_read_notifs_${widget.user.id}.json');
      if (await file.exists()) {
        final content = await file.readAsString();
        final list = jsonDecode(content) as List;
        final set = _readNotifIdsByUser.putIfAbsent(widget.user.id, () => <String>{});
        set.addAll(list.map((e) => e.toString()));
        if (mounted) setState(() {});
      }
    } catch (e) {
      debugPrint('Error loading read notifs: $e');
    }

    try {
      final snap = await FirebaseFirestore.instance
          .collection('user_notification_state')
          .doc(widget.user.id)
          .get();
      if (snap.exists && snap.data() != null) {
        final list = snap.data()!['read_ids'] as List<dynamic>? ?? [];
        final set = _readNotifIdsByUser.putIfAbsent(widget.user.id, () => <String>{});
        set.addAll(list.map((e) => e.toString()));
        if (mounted) setState(() {});
      }
    } catch (_) {}
  }

  Future<void> _saveReadNotifIds() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/lf_read_notifs_${widget.user.id}.json');
      final set = _readNotifIdsByUser[widget.user.id] ?? <String>{};
      await file.writeAsString(jsonEncode(set.toList()));
    } catch (e) {
      debugPrint('Error saving read notifs: $e');
    }

    try {
      final set = _readNotifIdsByUser[widget.user.id] ?? <String>{};
      if (set.isNotEmpty) {
        await FirebaseFirestore.instance
            .collection('user_notification_state')
            .doc(widget.user.id)
            .set({
          'read_ids': set.toList(),
          'updated_at': DateTime.now().toIso8601String(),
        }, SetOptions(merge: true));
      }
    } catch (e) {
      debugPrint('Error syncing read notifs to Firestore: $e');
    }
  }

  bool _isNotifRead(LostFoundNotificationItem n) {
    final sig = '${n.title.trim()}|${n.message.trim()}';
    return n.isRead || _readNotifIds.contains(n.id) || _readNotifIds.contains(sig);
  }

  void _markNotifRead(LostFoundNotificationItem n) {
    final sig = '${n.title.trim()}|${n.message.trim()}';
    _readNotifIds.add(n.id);
    _readNotifIds.add(sig);
  }

  void _markMatchChatNotifsRead(String matchId) {
    final notifs = _getComputedNotifications();
    final matchNotifs = notifs.where((n) => n.matchId == matchId).toList();
    if (matchNotifs.isNotEmpty) {
      final idsToMark = <String>[];
      setState(() {
        for (final n in matchNotifs) {
          _markNotifRead(n);
          idsToMark.add(n.id);
          idsToMark.add('${n.title.trim()}|${n.message.trim()}');
        }
      });
      _saveReadNotifIds();
      FirebaseRealtimeService.markAllNotificationsAsRead(widget.user.id, idsToMark);
    }
  }

  void _onFormFieldChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _notifSubscription?.cancel();
    _chatSubscription?.cancel();
    _matchesSubscription?.cancel();
    _searchController.dispose();
    _reportTitleController.removeListener(_onFormFieldChanged);
    _reportLocationController.removeListener(_onFormFieldChanged);
    _reportDateController.removeListener(_onFormFieldChanged);
    _reportContactController.removeListener(_onFormFieldChanged);
    _reportDescController.removeListener(_onFormFieldChanged);

    _reportTitleController.dispose();
    _reportLocationController.dispose();
    _reportDateController.dispose();
    _reportContactController.dispose();
    _reportDescController.dispose();
    super.dispose();
  }

  int get _unreadNotifCount {
    final notifs = _getComputedNotifications();
    return notifs.where((n) => !_isNotifRead(n)).length;
  }

  int get _unreadChatMessagesCount {
    final userConversations = _getUserMatchConversations();
    int unreadCount = 0;
    for (final conv in userConversations) {
      final mId = conv.matchId;
      final incomingMatchMsgs = _incomingChatMessages.where((msg) {
        final belongsToMatch = msg.matchId == mId ||
            (conv.myItem.matchId != null && msg.matchId == conv.myItem.matchId) ||
            (conv.otherItem?.matchId != null && msg.matchId == conv.otherItem!.matchId) ||
            msg.matchId == 'M_${conv.myItem.id}' ||
            (conv.otherItem != null && msg.matchId == 'M_${conv.otherItem!.id}');
        final isFromOtherUser = msg.senderId.trim() != widget.user.id.trim() &&
            msg.senderName.trim() != widget.user.name.trim();
        return belongsToMatch && isFromOtherUser;
      });

      for (final msg in incomingMatchMsgs) {
        final notifId = 'chat_msg_${msg.id}';
        if (!_readNotifIds.contains(notifId)) {
          unreadCount++;
        }
      }
    }
    return unreadCount;
  }

  String _formatNotifDateTime(DateTime t) {
    final now = DateTime.now();
    final isToday = t.year == now.year && t.month == now.month && t.day == now.day;
    final yesterday = now.subtract(const Duration(days: 1));
    final isYesterday = t.year == yesterday.year && t.month == yesterday.month && t.day == yesterday.day;

    final yyyy = t.year.toString();
    final mm = t.month.toString().padLeft(2, '0');
    final dd = t.day.toString().padLeft(2, '0');
    final dateStr = '$yyyy-$mm-$dd';

    final hour24 = t.hour;
    final hour12 = hour24 == 0 ? 12 : (hour24 > 12 ? hour24 - 12 : hour24);
    final ampm = hour24 >= 12 ? 'PM' : 'AM';
    final minute = t.minute.toString().padLeft(2, '0');
    final timeStr = '$hour12:$minute $ampm';

    if (t.hour == 0 && t.minute == 0) {
      if (isToday) return '$dateStr · Today';
      if (isYesterday) return '$dateStr · Yesterday';
      return dateStr;
    }

    if (isToday) {
      return '$dateStr · Today, $timeStr';
    } else if (isYesterday) {
      return '$dateStr · Yesterday, $timeStr';
    } else {
      return '$dateStr · $timeStr';
    }
  }

  List<LostFoundNotificationItem> _getComputedNotifications() {
    final List<LostFoundNotificationItem> list = [];
    final Set<String> seenNotifIds = {};
    final Set<String> seenSignatures = {};

    void addNotification(LostFoundNotificationItem notif) {
      if (notif.title.trim().isEmpty || notif.message.trim().isEmpty) return;
      final sig = '${notif.title.trim()}|${notif.message.trim()}';
      if (!seenNotifIds.contains(notif.id) && !seenSignatures.contains(sig)) {
        seenNotifIds.add(notif.id);
        seenSignatures.add(sig);
        list.add(notif);
      }
    }

    for (final item in _activeItems) {
      if (!_isAuthor(item) || item.title.trim().isEmpty || item.isAdminPost) continue;

      final s = item.status.toLowerCase().trim();
      final date = item.updatedAt ?? item.createdAt ?? (DateTime.tryParse(item.date) ?? DateTime(2026, 1, 1));
      String resolvedMatchId = (item.matchId != null && item.matchId!.isNotEmpty && !item.matchId!.startsWith('M_LF')) ? item.matchId! : '';
      if (resolvedMatchId.isEmpty && item.matchedItemId != null) {
        final rec = _userMatchRecords.where((r) {
          final l = (r['lost_item_id'] ?? '').toString();
          final f = (r['found_item_id'] ?? '').toString();
          return (l == item.id && f == item.matchedItemId) || (f == item.id && l == item.matchedItemId);
        }).firstOrNull;
        if (rec != null && rec['match_id'] != null) {
          resolvedMatchId = rec['match_id'].toString().trim();
        }
      }

      // 1. Potential match / "This is Mine!" claimed by another user
      if (s.contains('potential') ||
          ((item.matchedItemId != null && item.matchedItemId!.isNotEmpty) &&
              !item.isClosed &&
              s != 'matched' &&
              s != 'pending claim' &&
              s != 'pending_claim')) {
        final id = 'lf_pot_${item.id}_${item.matchedItemId ?? ""}';
        addNotification(LostFoundNotificationItem(
          id: id,
          title: item.isFound ? 'Someone clicked "This is Mine!"' : 'Potential Match Connected',
          message: 'Your ${item.type.name} post "${item.title}" is linked with item #${item.matchedItemId ?? ""}. Tap to view.',
          time: date,
          icon: Icons.front_hand_outlined,
          iconColor: const Color(0xFF2563EB),
          iconBg: const Color(0xFFDBEAFE),
          targetItem: item,
          matchId: resolvedMatchId,
          isRead: _readNotifIds.contains(id),
        ));
      }

      // 2. Confirmed Matched
      if (s == 'matched') {
        final id = 'lf_match_${item.id}';
        addNotification(LostFoundNotificationItem(
          id: id,
          title: 'Post Matched & Confirmed',
          message: 'Founder confirmed match for "${item.title}". Handover meetup coordination is active.',
          time: date,
          icon: Icons.handshake_outlined,
          iconColor: const Color(0xFF16A34A),
          iconBg: const Color(0xFFDCFCE7),
          targetItem: item,
          matchId: resolvedMatchId,
          isRead: _readNotifIds.contains(id),
        ));
      }

      // 3. Pending Claim (Handover Proof Submitted)
      if (s == 'pending claim' || s == 'pending_claim') {
        final id = 'lf_proof_${item.id}';
        addNotification(LostFoundNotificationItem(
          id: id,
          title: 'Handover Proof Submitted',
          message: 'Proof photo submitted for "${item.title}". Please confirm claim.',
          time: date,
          icon: Icons.camera_alt_outlined,
          iconColor: const Color(0xFFD97706),
          iconBg: const Color(0xFFFEF3C7),
          targetItem: item,
          matchId: resolvedMatchId,
          isRead: _readNotifIds.contains(id),
        ));
      }

      // 4. Closed / Claimed
      if (item.isClosed) {
        final id = 'lf_close_${item.id}';
        addNotification(LostFoundNotificationItem(
          id: id,
          title: 'Item Claimed & Closed',
          message: '"${item.title}" was successfully claimed and returned.',
          time: date,
          icon: Icons.check_circle_outline,
          iconColor: const Color(0xFF1D4ED8),
          iconBg: const Color(0xFFDBEAFE),
          targetItem: item,
          matchId: resolvedMatchId,
          isRead: _readNotifIds.contains(id),
        ));
      }
    }

    // 5. Real-time Incoming Chat Messages from the other party on user's matches
    final userConversations = _getUserMatchConversations();
    for (final conv in userConversations) {
      final mId = conv.matchId;

      final incomingMatchMsgs = _incomingChatMessages.where((msg) {
        final belongsToMatch = msg.matchId == mId ||
            (conv.myItem.matchId != null && msg.matchId == conv.myItem.matchId) ||
            (conv.otherItem?.matchId != null && msg.matchId == conv.otherItem!.matchId) ||
            msg.matchId == 'M_${conv.myItem.id}' ||
            (conv.otherItem != null && msg.matchId == 'M_${conv.otherItem!.id}');
        final isFromOtherUser = msg.senderId.trim() != widget.user.id.trim() &&
            msg.senderName.trim() != widget.user.name.trim();
        return belongsToMatch && isFromOtherUser;
      }).toList();

      incomingMatchMsgs.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      int readShown = 0;
      for (final msg in incomingMatchMsgs) {
        final notifId = 'chat_msg_${msg.id}';
        final isRead = _readNotifIds.contains(notifId);

        // Show all unread messages, plus the single latest read message for reference
        if (!isRead || readShown < 1) {
          if (isRead) readShown++;

          final sender = msg.senderName.isNotEmpty
              ? msg.senderName
              : (conv.myItem.isLost ? 'Founder' : 'Owner');
          final itemTitle = conv.myItem.title.isNotEmpty ? conv.myItem.title : 'item';
          final content = msg.type == 'image'
              ? '📷 Sent a photo for "$itemTitle"'
              : '"${msg.text}" (re: $itemTitle)';

          addNotification(LostFoundNotificationItem(
            id: notifId,
            title: 'New message from $sender',
            message: content,
            time: msg.createdAt,
            icon: isRead ? Icons.chat_bubble_outline_rounded : Icons.mark_chat_unread_rounded,
            iconColor: isRead ? const Color(0xFF64748B) : const Color(0xFF7C3AED),
            iconBg: isRead ? const Color(0xFFF1F5F9) : const Color(0xFFF3E8FF),
            targetItem: conv.myItem,
            otherItem: conv.otherItem,
            matchId: mId,
            isRead: isRead,
          ));
        }
      }
    }

    // Always sort newest message on the top
    list.sort((a, b) => b.time.compareTo(a.time));
    return list;
  }

  void _showLostFoundNotificationsDialog() {
    int visibleLimit = 5;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (dialogCtx, setModalState) {
            final notifs = _getComputedNotifications();
            final unreadCount = notifs.where((n) => !_isNotifRead(n)).length;
            final displayedNotifs = notifs.take(visibleLimit).toList();
            final hasMore = notifs.length > visibleLimit;

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(dialogCtx).size.height * 0.72,
                maxWidth: 600,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      margin: const EdgeInsets.only(top: 12, bottom: 8),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.notifications_active_rounded, color: Color(0xFF0F1F3D), size: 22),
                            const SizedBox(width: 8),
                            const Text(
                              'Post Updates',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F1F3D),
                              ),
                            ),
                            if (unreadCount > 0) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDC2626),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '$unreadCount new',
                                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (unreadCount > 0)
                          TextButton(
                            onPressed: () {
                              final allIds = <String>[];
                              for (final n in notifs) {
                                final sig = '${n.title.trim()}|${n.message.trim()}';
                                _readNotifIds.add(n.id);
                                _readNotifIds.add(sig);
                                allIds.add(n.id);
                                allIds.add(sig);
                              }
                              setModalState(() {});
                              setState(() {});
                              _saveReadNotifIds();
                              FirebaseRealtimeService.markAllNotificationsAsRead(
                                widget.user.id,
                                allIds,
                              );
                            },
                            child: const Text('Mark all read', style: TextStyle(fontSize: 12)),
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),
                  Flexible(
                    child: notifs.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: const [
                                Icon(Icons.notifications_none_rounded, size: 48, color: Color(0xFF94A3B8)),
                                SizedBox(height: 12),
                                Text(
                                  'No post updates yet',
                                  style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF64748B)),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'When other users connect with your posts, match statuses change, or handover updates occur, they will appear here.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                                ),
                              ],
                            ),
                          )
                        : ConstrainedBox(
                            // Constrain height so the current 5 messages fit the viewport and scrolling down loads older messages
                            constraints: const BoxConstraints(maxHeight: 390),
                            child: NotificationListener<ScrollNotification>(
                              onNotification: (scrollInfo) {
                                if (scrollInfo is ScrollUpdateNotification &&
                                    (scrollInfo.scrollDelta ?? 0) > 0 &&
                                    scrollInfo.metrics.pixels >= scrollInfo.metrics.maxScrollExtent - 24) {
                                  if (notifs.length > visibleLimit || _postUpdatesFetchLimit <= visibleLimit) {
                                    visibleLimit += 5;
                                    setModalState(() {});
                                    _loadMorePostUpdatesFromFirestore(visibleLimit).then((_) {
                                      if (mounted) setModalState(() {});
                                    });
                                  }
                                }
                                return false;
                              },
                              child: ListView.separated(
                                shrinkWrap: true,
                                physics: const AlwaysScrollableScrollPhysics(),
                                itemCount: displayedNotifs.length + (hasMore ? 1 : 0),
                                separatorBuilder: (context, index) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                                itemBuilder: (itemCtx, i) {
                                  if (i >= displayedNotifs.length) {
                                    return InkWell(
                                      onTap: () {
                                        visibleLimit += 5;
                                        setModalState(() {});
                                        _loadMorePostUpdatesFromFirestore(visibleLimit).then((_) {
                                          if (mounted) setModalState(() {});
                                        });
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 12),
                                        alignment: Alignment.center,
                                        child: Text(
                                          'Scroll down to load older messages (${notifs.length - displayedNotifs.length} more)...',
                                          style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    );
                                  }

                                  final n = displayedNotifs[i];
                                  final isItemRead = _isNotifRead(n);

                              return InkWell(
                                onTap: () {
                                  _markNotifRead(n);
                                  setModalState(() {});
                                  setState(() {});
                                  _saveReadNotifIds();
                                  FirebaseRealtimeService.markAllNotificationsAsRead(
                                    widget.user.id,
                                    [n.id, '${n.title.trim()}|${n.message.trim()}'],
                                  );
                                  Navigator.pop(sheetCtx);

                                  if (n.matchId != null && n.matchId!.isNotEmpty && n.targetItem != null) {
                                    _markMatchChatNotifsRead(n.matchId!);
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (ctx) => LostFoundChatScreen(
                                          user: widget.user,
                                          theme: widget.theme,
                                          matchId: n.matchId!,
                                          lostItemId: n.targetItem!.isLost ? n.targetItem!.id : (n.otherItem?.id ?? ''),
                                          foundItemId: n.targetItem!.isFound ? n.targetItem!.id : (n.otherItem?.id ?? ''),
                                          currentItem: n.targetItem,
                                          otherItem: n.otherItem,
                                          onStatusChanged: _fetchItems,
                                        ),
                                      ),
                                    ).then((_) => _fetchItems());
                                  } else if (n.targetItem != null) {
                                    setState(() {
                                      _selectedItem = n.targetItem;
                                      _viewMode = 'detail';
                                    });
                                  }
                                },
                                child: Container(
                                  color: isItemRead ? Colors.white : const Color(0xFFEFF6FF),
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: n.iconBg,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(n.icon, size: 18, color: n.iconColor),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    n.title,
                                                    style: TextStyle(
                                                      fontWeight: isItemRead ? FontWeight.w600 : FontWeight.w800,
                                                      fontSize: 13.5,
                                                      color: const Color(0xFF0F1F3D),
                                                    ),
                                                  ),
                                                ),
                                                if (!isItemRead)
                                                  Container(
                                                    width: 7,
                                                    height: 7,
                                                    decoration: const BoxDecoration(
                                                      color: Color(0xFF2563EB),
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              n.message,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: isItemRead ? const Color(0xFF64748B) : const Color(0xFF334155),
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              _formatNotifDateTime(n.time),
                                              style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  List<UserMatchConversation> _getUserMatchConversations() {
    final List<UserMatchConversation> conversations = [];
    final Set<String> processedItemPairs = {};
    final Set<String> processedMatchIds = {};
    final myCleanUid = widget.user.id.toLowerCase().replaceAll('student_', '').trim();

    // 1. Primary source: User match records from item_match_results (includes Potential, Matched, Pending Claim, Closed, Unmatched, Unlinked)
    for (final m in _userMatchRecords) {
      final mId = (m['match_id'] ?? '').toString().trim();
      final lostId = (m['lost_item_id'] ?? '').toString().trim();
      final foundId = (m['found_item_id'] ?? '').toString().trim();
      if (mId.isEmpty || lostId.isEmpty || foundId.isEmpty) continue;

      final lostUserId = (m['lost_user_id'] ?? '').toString().toLowerCase().replaceAll('student_', '').trim();
      final foundUserId = (m['found_user_id'] ?? '').toString().toLowerCase().replaceAll('student_', '').trim();
      if (lostUserId != myCleanUid && foundUserId != myCleanUid) continue;

      final pairKey = [lostId, foundId]..sort();
      final pairString = pairKey.join('_');
      if (processedItemPairs.contains(pairString) || processedMatchIds.contains(mId)) continue;
      processedItemPairs.add(pairString);
      processedMatchIds.add(mId);

      final matchStatus = (m['match_status'] ?? 'Potential Match').toString().trim();
      final statusLower = matchStatus.toLowerCase();
      final isEndedOrClosed = ['closed', 'claimed', 'returned', 'unmatched', 'unlinked', 'rejected', 'dismissed'].contains(statusLower);

      final lostItem = _activeItems.where((x) => x.id == lostId).firstOrNull ??
          LostItem(
            id: lostId,
            userId: m['lost_user_id']?.toString(),
            type: LostItemType.lost,
            category: (m['lost_category'] ?? 'Others').toString(),
            title: (m['lost_title'] ?? 'Lost Item #$lostId').toString(),
            description: '',
            location: '',
            date: '',
            status: (m['lost_status'] ?? matchStatus).toString(),
            author: (m['lost_author'] ?? 'Student').toString(),
            contact: (m['lost_email'] ?? '').toString(),
          );
      final foundItem = _activeItems.where((x) => x.id == foundId).firstOrNull ??
          LostItem(
            id: foundId,
            userId: m['found_user_id']?.toString(),
            type: LostItemType.found,
            category: (m['found_category'] ?? 'Others').toString(),
            title: (m['found_title'] ?? 'Found Item #$foundId').toString(),
            description: '',
            location: '',
            date: '',
            status: (m['found_status'] ?? matchStatus).toString(),
            author: (m['found_author'] ?? 'Finder').toString(),
            contact: (m['found_email'] ?? '').toString(),
          );

      final isMyLost = lostUserId == myCleanUid;
      final myItem = isMyLost ? lostItem : foundItem;
      final otherItem = isMyLost ? foundItem : lostItem;

      final cleanMatchStatus = (matchStatus == 'Potential' || matchStatus == 'Potential Owner Match')
          ? 'Potential Match'
          : matchStatus;
      conversations.add(UserMatchConversation(
        matchId: mId,
        myItem: myItem,
        otherItem: otherItem,
        status: cleanMatchStatus,
        isClosed: isEndedOrClosed,
      ));
    }

    // 2. Fallback: any active items with matchedItemId not already included
    for (final item in _activeItems) {
      if (!_isAuthor(item)) continue;
      if (item.matchedItemId == null || item.matchedItemId!.isEmpty) continue;

      final pairKey = [item.id, item.matchedItemId!].toList()..sort();
      final pairString = pairKey.join('_');
      if (processedItemPairs.contains(pairString)) continue;
      processedItemPairs.add(pairString);

      String mId = (item.matchId != null && item.matchId!.isNotEmpty && !item.matchId!.startsWith('M_LF')) ? item.matchId! : '';
      if (mId.isEmpty && item.matchedItemId != null) {
        final rec = _userMatchRecords.where((r) {
          final l = (r['lost_item_id'] ?? '').toString();
          final f = (r['found_item_id'] ?? '').toString();
          return (l == item.id && f == item.matchedItemId) || (f == item.id && l == item.matchedItemId);
        }).firstOrNull;
        if (rec != null && rec['match_id'] != null) {
          mId = rec['match_id'].toString().trim();
        }
      }
      if (mId.isEmpty || mId.startsWith('M_LF')) continue;
      if (processedMatchIds.contains(mId)) continue;
      processedMatchIds.add(mId);

      final other = _activeItems.where((x) => x.id == item.matchedItemId).firstOrNull;

      final cleanItemStatus = (item.status == 'Potential Owner Match' || item.status == 'Potential')
          ? 'Potential Match'
          : item.status;
      conversations.add(UserMatchConversation(
        matchId: mId,
        myItem: item,
        otherItem: other,
        status: cleanItemStatus,
        isClosed: item.isClosed,
      ));
    }

    return conversations;
  }

  void _showMatchConversationsDialog() {
    // Trigger background refresh of user's match records so dialog is always live
    ApiService.getLostFoundUserMatches(userId: widget.user.id).then((records) {
      if (mounted) {
        setState(() {
          _userMatchRecords = records;
        });
      }
    });

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final conversations = _getUserMatchConversations();
        final activeList = conversations.where((c) {
          final s = c.status.toLowerCase().trim();
          return !['closed', 'claimed', 'returned', 'unmatched', 'unlinked', 'rejected', 'dismissed'].contains(s) && !c.isClosed;
        }).toList();
        final closedList = conversations.where((c) {
          final s = c.status.toLowerCase().trim();
          return ['closed', 'claimed', 'returned'].contains(s) || (c.isClosed && !['unmatched', 'unlinked', 'rejected', 'dismissed'].contains(s));
        }).toList();
        final unmatchedList = conversations.where((c) {
          final s = c.status.toLowerCase().trim();
          return ['unmatched', 'unlinked', 'rejected', 'dismissed'].contains(s);
        }).toList();

        final activeCount = activeList.length;
        String selectedTab = activeCount > 0 ? 'Active' : 'All';

        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            List<UserMatchConversation> displayList;
            if (selectedTab == 'Active') {
              displayList = activeList;
            } else if (selectedTab == 'Closed') {
              displayList = closedList;
            } else if (selectedTab == 'Unmatched') {
              displayList = unmatchedList;
            } else {
              displayList = conversations;
            }

            Widget buildFilterTab(String title, int count) {
              final isSelected = selectedTab == title;
              return InkWell(
                onTap: () => setModalState(() => selectedTab = title),
                borderRadius: BorderRadius.circular(20),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: isSelected ? const Color(0xFF0F1F3D) : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected ? const Color(0xFF0F1F3D) : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                          color: isSelected ? Colors.white : const Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: isSelected ? Colors.white.withValues(alpha: 0.22) : const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: isSelected ? Colors.white : const Color(0xFF475569),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetCtx).size.height * 0.75,
                maxWidth: 600,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      margin: const EdgeInsets.only(top: 12, bottom: 8),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.forum_outlined, color: Color(0xFF0F1F3D), size: 22),
                            const SizedBox(width: 8),
                            const Text(
                              'Match Conversations',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F1F3D),
                              ),
                            ),
                            if (activeCount > 0) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFF93C5FD)),
                                ),
                                child: Text(
                                  '$activeCount active',
                                  style: const TextStyle(color: Color(0xFF1D4ED8), fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: () => Navigator.pop(sheetCtx),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),

                  // Tab Filter Row for Active, Closed, and Unmatched conversations
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          buildFilterTab('All', conversations.length),
                          const SizedBox(width: 8),
                          buildFilterTab('Active', activeList.length),
                          const SizedBox(width: 8),
                          buildFilterTab('Closed', closedList.length),
                          const SizedBox(width: 8),
                          buildFilterTab('Unmatched', unmatchedList.length),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),

                  Flexible(
                    child: displayList.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  selectedTab == 'Active'
                                      ? Icons.chat_bubble_outline_rounded
                                      : (selectedTab == 'Closed' ? Icons.check_circle_outline : Icons.link_off),
                                  size: 48,
                                  color: const Color(0xFF94A3B8),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'No $selectedTab match conversations',
                                  style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF64748B)),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  selectedTab == 'Active'
                                      ? 'When you connect a Lost and Found item, live coordination chats will appear here.'
                                      : (selectedTab == 'Closed'
                                          ? 'Handed over and returned match cases will appear here.'
                                          : 'Disconnected or unlinked match records will appear here.'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: displayList.length,
                            separatorBuilder: (context, index) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                            itemBuilder: (itemCtx, i) {
                              final conv = displayList[i];
                          final isClosed = conv.isClosed;

                          return InkWell(
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              _markMatchChatNotifsRead(conv.matchId);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (ctx) => LostFoundChatScreen(
                                    user: widget.user,
                                    theme: widget.theme,
                                    matchId: conv.matchId,
                                    lostItemId: conv.myItem.isLost ? conv.myItem.id : (conv.otherItem?.id ?? ''),
                                    foundItemId: conv.myItem.isFound ? conv.myItem.id : (conv.otherItem?.id ?? ''),
                                    currentItem: conv.myItem,
                                    otherItem: conv.otherItem,
                                    onStatusChanged: _fetchItems,
                                  ),
                                ),
                              ).then((_) => _fetchItems());
                            },
                            child: Container(
                              color: isClosed ? const Color(0xFFF8FAFC) : Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                              child: Row(
                                children: [
                                  // Dual Item Thumbnail Stack
                                  SizedBox(
                                    width: 52,
                                    height: 44,
                                    child: Stack(
                                      children: [
                                        Positioned(
                                          left: 0,
                                          top: 0,
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(6),
                                            child: Container(
                                              width: 32,
                                              height: 32,
                                              color: const Color(0xFFF1F5F9),
                                              child: (conv.myItem.images?.isNotEmpty == true && conv.myItem.images!.first.isNotEmpty)
                                                  ? buildSafeImage(conv.myItem.images!.first, fit: BoxFit.cover)
                                                  : (conv.myItem.isLost
                                                      ? buildSafeImage(kLostPlaceholderImageBase64, fit: BoxFit.cover)
                                                      : const Icon(Icons.inventory_2, size: 16, color: Color(0xFF94A3B8))),
                                            ),
                                          ),
                                        ),
                                        if (conv.otherItem != null)
                                          Positioned(
                                            right: 0,
                                            bottom: 0,
                                            child: ClipRRect(
                                              borderRadius: BorderRadius.circular(6),
                                              child: Container(
                                                width: 30,
                                                height: 30,
                                                decoration: BoxDecoration(
                                                  border: Border.all(color: Colors.white, width: 1.5),
                                                  borderRadius: BorderRadius.circular(6),
                                                  color: const Color(0xFFEDE9FE),
                                                ),
                                                child: (conv.otherItem?.images?.isNotEmpty == true && conv.otherItem!.images!.first.isNotEmpty)
                                                    ? buildSafeImage(conv.otherItem!.images!.first, fit: BoxFit.cover)
                                                    : (conv.otherItem?.isLost == true
                                                        ? buildSafeImage(kLostPlaceholderImageBase64, fit: BoxFit.cover)
                                                        : const Icon(Icons.inventory_2, size: 14, color: Color(0xFF6B21A8))),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${conv.myItem.title} ↔ ${conv.otherItem?.title ?? "Matched Item"}',
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Color(0xFF0F1F3D)),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Builder(
                                              builder: (_) {
                                                final stLower = conv.status.toLowerCase();
                                                final isUnmatchedOrUnlinked = ['unmatched', 'unlinked', 'rejected', 'dismissed'].contains(stLower);
                                                final isClaimedClosed = ['closed', 'claimed', 'returned'].contains(stLower);
                                                Color badgeBg;
                                                Color badgeText;
                                                if (isUnmatchedOrUnlinked) {
                                                  badgeBg = const Color(0xFFFEE2E2);
                                                  badgeText = const Color(0xFFDC2626);
                                                } else if (isClaimedClosed) {
                                                  badgeBg = const Color(0xFFDBEAFE);
                                                  badgeText = const Color(0xFF1D4ED8);
                                                } else if (stLower.contains('potential')) {
                                                  badgeBg = const Color(0xFFF3E8FF);
                                                  badgeText = const Color(0xFF7E22CE);
                                                } else if (stLower == 'matched') {
                                                  badgeBg = const Color(0xFFECFDF5);
                                                  badgeText = const Color(0xFF047857);
                                                } else if (stLower.contains('claim')) {
                                                  badgeBg = const Color(0xFFF0FDFA);
                                                  badgeText = const Color(0xFF0F766E);
                                                } else {
                                                  badgeBg = conv.myItem.statusBgColor;
                                                  badgeText = conv.myItem.statusTextColor;
                                                }
                                                return Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: badgeBg,
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    conv.status,
                                                    style: TextStyle(
                                                      fontSize: 9.5,
                                                      fontWeight: FontWeight.bold,
                                                      color: badgeText,
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          'Case #${conv.matchId} · Linked with item #${conv.otherItem?.id ?? conv.myItem.matchedItemId}',
                                          style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(Icons.arrow_forward_ios, size: 14, color: Color(0xFF94A3B8)),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
          },
        );
      },
    );
  }

  Widget _buildCategoryFilterChip(String label, String value) {
    final isSelected = _selectedCategoryFilter == value;
    return GestureDetector(
      onTap: () {
        setState(() => _selectedCategoryFilter = value);
      },
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? widget.theme.primary : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? widget.theme.primary : const Color(0xFFD4C9B4),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            color: isSelected ? Colors.white : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }

  int _compareItemsDate(LostItem a, LostItem b) {
    final dtA = a.createdAt ?? DateTime.tryParse(a.formattedDateTime) ?? DateTime.tryParse(a.date) ?? DateTime(1970);
    final dtB = b.createdAt ?? DateTime.tryParse(b.formattedDateTime) ?? DateTime.tryParse(b.date) ?? DateTime(1970);
    final cmp = dtB.compareTo(dtA);
    if (cmp != 0) return cmp;
    return b.id.compareTo(a.id);
  }

  /// Validation: ALL fields are strictly required (photo is optional only for Lost posts with No Image toggle)
  bool get _isFormValid {
    final hasValidImage = (_reportType == LostItemType.lost && _noImageForLost) ||
        (_selectedImageBase64 != null && _selectedImageBase64!.isNotEmpty);

    return _reportTitleController.text.trim().isNotEmpty &&
        _reportLocationController.text.trim().isNotEmpty &&
        _reportDateController.text.trim().isNotEmpty &&
        _reportContactController.text.trim().isNotEmpty &&
        _reportDescController.text.trim().isNotEmpty &&
        hasValidImage;
  }

  Future<void> _fetchItems() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        ApiService.getLostFoundItems(),
        ApiService.getLostFoundUserMatches(userId: widget.user.id),
      ]);
      final list = results[0];
      final userMatches = results[1] as List<Map<String, dynamic>>;

      if (list.isNotEmpty) {
        if (mounted) {
          final mapped = list.map((item) => LostItem.fromJson(item as Map<String, dynamic>)).toList();
          final Map<String, LostItem> uniqueMap = {};
          for (final it in mapped) {
            if (!uniqueMap.containsKey(it.id)) {
              uniqueMap[it.id] = it;
            }
          }
          final deduplicated = uniqueMap.values.toList();
          setState(() {
            _dbItems = deduplicated;
            _userMatchRecords = userMatches;
            if (_selectedItem != null) {
              _selectedItem = deduplicated.where((x) => x.id == _selectedItem!.id).firstOrNull;
            }
            _isLoading = false;
          });
          // Also sync to Firestore in background
          FirebaseRealtimeService.syncLostFoundToFirestore(deduplicated);
        }
        return;
      } else if (mounted) {
        setState(() {
          _userMatchRecords = userMatches;
        });
      }
    } catch (e) {
      debugPrint('Error fetching lost & found from DB: $e');
    }

    if (mounted) {
      setState(() {
        _dbItems = widget.items ?? [];
        _isLoading = false;
      });
    }
  }

  List<LostItem> get _activeItems => _dbItems.isNotEmpty ? _dbItems : (widget.items ?? []);

  bool _isAuthor(LostItem item) {
    return _isStrictAuthor(item);
  }

  bool _isStrictAuthor(LostItem item) {
    final uId = widget.user.id.toLowerCase().replaceAll('student_', '').trim();
    final uEmail = (widget.user.email ?? '').toLowerCase().trim();
    final itemContact = item.contact.toLowerCase().trim();
    final itemUserId = (item.userId ?? '').toLowerCase().replaceAll('student_', '').trim();

    // 1. If item has an explicit userId recorded, strictly compare by userId (or email)
    if (itemUserId.isNotEmpty) {
      return itemUserId == uId || (uEmail.isNotEmpty && itemUserId == uEmail);
    }
    // 2. Fallback if legacy item had no userId: match email or userId in contact
    if (uEmail.isNotEmpty && (itemContact == uEmail || itemContact.contains(uEmail))) {
      return true;
    }
    if (uId.isNotEmpty && (itemContact == uId || itemContact.contains(uId))) {
      return true;
    }
    return false;
  }

  bool _areSameAuthor(LostItem a, LostItem b) {
    final aId = (a.userId ?? '').trim().toLowerCase();
    final bId = (b.userId ?? '').trim().toLowerCase();
    if (aId.isNotEmpty && bId.isNotEmpty && aId == bId) return true;

    final aContact = a.contact.trim().toLowerCase();
    final bContact = b.contact.trim().toLowerCase();
    if (aContact.isNotEmpty && bContact.isNotEmpty && aContact == bContact) return true;

    if (_isStrictAuthor(a) && _isStrictAuthor(b)) return true;

    return false;
  }

  bool _canDeleteItem(LostItem item) {
    // Admin posts cannot be deleted by students/users
    if (item.isAdminPost) return false;
    // Only the logged-in user who created the post can delete it
    if (!_isStrictAuthor(item)) return false;
    final status = item.status.toLowerCase().trim();
    if (['matched', 'pending claim', 'pending_claim', 'closed', 'claimed', 'returned'].contains(status)) {
      return false;
    }
    return true;
  }

  Future<void> _confirmDeleteItem(LostItem item) async {
    if (!_canDeleteItem(item)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFDC2626),
          content: Text('Posts with active or resolved matches (Matched, Pending Claim, Closed) cannot be deleted.'),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Post?'),
        content: Text(
          'Are you sure you want to delete "${item.title}"? This item will be removed from the public campus directory.\n\n(Record remains safely archived on server for history and audit).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isLoading = true);

    // 1. Soft delete on RDS
    final success = await ApiService.deleteLostFoundItem(
      itemId: item.id,
      userId: widget.user.id,
    );

    // 2. Soft delete on Firestore
    await FirebaseRealtimeService.deleteLostFoundItem(item.id);

    if (mounted) {
      if (_viewMode == 'detail') {
        _viewMode = 'list';
        _selectedItem = null;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: success ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
          content: Text(
            success ? 'Post deleted' : 'Failed to delete post. Please try again.',
          ),
        ),
      );
    }

    // Refresh list
    await _fetchItems();
  }

  Future<void> _handleUnmatchFromDetail(LostItem item, [String? specificMatchId]) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Unmatched?'),
        content: const Text(
          'This will disconnect the matching and return both items to Pending status. The chatbox will end for texting, but will still be displayed in the text icon for record.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Unmatched', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isLoading = true);

    // Resolve matchId if null or placeholder
    String? mId = specificMatchId ?? item.matchId;
    if (mId == null || mId == 'M00000001') {
      final detail = await ApiService.getLostFoundMatchDetail(itemId: item.id, userId: widget.user.id);
      if (detail != null && detail['match_id'] != null) {
        mId = detail['match_id'].toString();
      }
    }

    final res = await ApiService.unmatchLostFoundDetail(matchId: mId, itemId: item.id);
    final success = res != null && res['status'] == 'success';

    if (mId != null && mId.isNotEmpty) {
      final lostId = (res?['lost_item_id']?.toString() ?? '').trim();
      final foundId = (res?['found_item_id']?.toString() ?? '').trim();
      final foundNewStatus = (res?['found_new_status']?.toString() ?? 'Pending').trim();
      final foundNewMatchedId = (res?['found_new_matched_id']?.toString() ?? '').trim();

      await FirebaseRealtimeService.syncMatchStatusToFirestore(
        matchId: mId,
        status: 'Unmatched',
        lostItemId: lostId.isNotEmpty ? lostId : null,
        foundItemId: foundId.isNotEmpty ? foundId : null,
      );
      if (lostId.isNotEmpty) {
        await FirebaseRealtimeService.updateLostFoundItemStatus(
          itemId: lostId,
          status: 'Pending',
          matchedItemId: '',
        );
      }
      if (foundId.isNotEmpty) {
        await FirebaseRealtimeService.updateLostFoundItemStatus(
          itemId: foundId,
          status: foundNewStatus,
          matchedItemId: foundNewMatchedId,
        );
      }
      await FirebaseRealtimeService.sendMatchMessage(
        matchId: mId,
        senderId: widget.user.id,
        senderName: widget.user.name,
        text: '❌ Match disconnected (Unmatched). Chat has ended for texting and is kept in your records.',
        type: 'system',
      );
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: success ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
          content: Text(
            success ? 'Match disconnected (Unmatched). Chat ended for texting and saved in text icon for record.' : 'Failed to unmatch. Please try again.',
          ),
        ),
      );
    }

    await _fetchItems();
    if (mounted && _selectedItem != null) {
      final updated = _activeItems.where((x) => x.id == _selectedItem!.id).firstOrNull;
      setState(() {
        _selectedItem = updated;
        _isLoading = false;
      });
    }
  }

  Future<void> _handleThisIsMine(LostItem foundItem) async {
    // Prevent self-matching
    if (_isStrictAuthor(foundItem)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFDC2626),
          content: Text('You cannot claim or connect with your own found post.'),
        ),
      );
      return;
    }

    // Find eligible lost posts by current user that do not share the same author
    final eligibleLostPosts = _activeItems.where((x) =>
      x.isLost &&
      _isStrictAuthor(x) &&
      !_areSameAuthor(x, foundItem) &&
      !['matched', 'pending claim', 'pending_claim', 'closed', 'claimed', 'returned'].contains(x.status.toLowerCase()) &&
      (x.matchedItemId == null || x.matchedItemId!.isEmpty)
    ).toList();

    // Bottom sheet to choose an existing lost post OR auto-create one
    final dynamic selectedResult = await showModalBottomSheet<dynamic>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'This is Mine! (Link Lost Post)',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF0F1F3D)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                eligibleLostPosts.isNotEmpty
                    ? 'Select which of your reported lost items corresponds to found "${foundItem.title}", or automatically create a new one:'
                    : 'You haven\'t reported a corresponding lost item yet. You can automatically create a new lost post and connect with the founder:',
                style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 16),
              if (eligibleLostPosts.isNotEmpty) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: eligibleLostPosts.length,
                    separatorBuilder: (context, index) => const SizedBox(height: 8),
                    itemBuilder: (ctx, idx) {
                      final lp = eligibleLostPosts[idx];
                      return ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                        tileColor: const Color(0xFFFAF8F5),
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.search, color: Color(0xFFDC2626), size: 20),
                        ),
                        title: Text(lp.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        subtitle: Text('${lp.category} · Reported ${lp.formattedDateTime}', style: const TextStyle(fontSize: 12)),
                        trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Color(0xFF64748B)),
                        onTap: () => Navigator.pop(ctx, lp),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
              ],
              // Button above Cancel to automatically create lost post
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.pop(ctx, '__auto_create__'),
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  label: const Text(
                    'Automatically Create Lost Post & Connect',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: widget.theme.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, null),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (selectedResult == null) return;

    if (selectedResult == '__auto_create__') {
      setState(() => _isLoading = true);

      final userEmail = (widget.user.email != null && widget.user.email!.isNotEmpty)
          ? widget.user.email!
          : (widget.user.id.contains('@') ? widget.user.id : '${widget.user.id}@student.tarc.edu.my');

      final newReport = await ApiService.reportLostFoundItemDetail(
        userId: widget.user.id,
        itemType: 'Lost',
        title: foundItem.title,
        category: foundItem.category,
        location: foundItem.location,
        description: 'Auto-created claim report by student (${widget.user.name}) for found item #${foundItem.id}: "${foundItem.title}".',
        dateReported: DateTime.now().toIso8601String().split('T').first,
        imageUrl: kLostPlaceholderImageBase64,
        images: [kLostPlaceholderImageBase64],
        status: 'Potential Match',
        matchedItemId: foundItem.id,
      );

      if (newReport != null && newReport['item_id'] != null) {
        final newLostId = newReport['item_id'].toString();

        final now = DateTime.now();
        final nowStr = now.toString().substring(0, 19);
        final createdLost = LostItem(
          id: newLostId,
          userId: widget.user.id,
          type: LostItemType.lost,
          category: foundItem.category,
          title: foundItem.title,
          description: 'Auto-created claim report for found item #${foundItem.id}.',
          location: foundItem.location,
          date: now.toIso8601String().split('T').first,
          createdAt: now,
          createdAtStr: nowStr,
          status: 'Potential Match',
          author: widget.user.name,
          contact: userEmail,
          images: [kLostPlaceholderImageBase64],
          matchedItemId: foundItem.id,
        );

        await FirebaseRealtimeService.syncLostFoundToFirestore([createdLost]);
        await _executeMatchLinking(lostItem: createdLost, foundItem: foundItem);
      } else {
        if (mounted) {
          setState(() => _isLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFFDC2626),
              content: Text('Failed to auto-create claim post. Please try again.'),
            ),
          );
        }
      }
    } else if (selectedResult is LostItem) {
      await _executeMatchLinking(lostItem: selectedResult, foundItem: foundItem);
    }
  }

  Future<void> _executeMatchLinking({required LostItem lostItem, required LostItem foundItem}) async {
    // Prevent linking items belonging to the same author
    if (_areSameAuthor(lostItem, foundItem)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFFDC2626),
            content: Text('Cannot link lost and found posts belonging to the same author.'),
          ),
        );
      }
      return;
    }

    setState(() => _isLoading = true);

    final res = await ApiService.updateLostFoundStatusDetail(
      itemId: lostItem.id,
      status: 'Potential Match',
      matchedItemId: foundItem.id,
      otherItemId: foundItem.id,
      otherStatus: 'Potential Match',
      similarityScore: 0.95,
    );

    if (res != null && res['status'] == 'success') {
      await _fetchItems();

      if (mounted) {
        final refreshedFound = _activeItems.where((x) => x.id == foundItem.id).firstOrNull ?? foundItem;
        final refreshedLost = _activeItems.where((x) => x.id == lostItem.id).firstOrNull ?? lostItem;
        setState(() {
          _selectedItem = refreshedFound;
        });

        String matchId = res['match_id']?.toString() ?? '';
        if (matchId.isEmpty) {
          final matchDetail = await ApiService.getLostFoundMatchDetail(
            itemId: foundItem.id,
            userId: widget.user.id,
          );
          matchId = matchDetail?['match_id']?.toString() ?? 'M00000001';
        }

        await FirebaseRealtimeService.syncMatchStatusToFirestore(
          matchId: matchId,
          status: 'Potential Match',
          lostItemId: lostItem.id,
          foundItemId: foundItem.id,
          finderId: foundItem.userId,
          ownerId: widget.user.id,
        );

        if (mounted && context.mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (ctx) => LostFoundChatScreen(
                user: widget.user,
                theme: widget.theme,
                matchId: matchId,
                lostItemId: lostItem.id,
                foundItemId: foundItem.id,
                currentItem: refreshedFound,
                otherItem: refreshedLost,
                onStatusChanged: _fetchItems,
              ),
            ),
          ).then((_) async {
            await _fetchItems();
            if (mounted && _selectedItem != null) {
              setState(() {
                _selectedItem = _activeItems.where((x) => x.id == _selectedItem!.id).firstOrNull;
              });
            }
          });
        }
      }
    } else {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to link items. Please try again.')),
        );
      }
    }
  }

  /// Allow user to pick 1 image from device (Camera or Gallery)
  Future<void> _pickImageFromSource(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1200,
        maxHeight: 1200,
      );
      if (picked != null) {
        final bytes = await picked.readAsBytes();
        final base64Str = base64Encode(bytes);
        final ext = picked.name.split('.').last.toLowerCase();
        final mimeType = (ext == 'png')
            ? 'image/png'
            : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
        setState(() {
          _selectedImageBase64 = 'data:$mimeType;base64,$base64Str';
          _selectedImageName = picked.name;
        });
        return;
      }
    } catch (e) {
      debugPrint('image_picker fallback: $e');
    }

    // Secondary fallback for Desktop / PC
    try {
      const XTypeGroup typeGroup = XTypeGroup(
        label: 'images',
        extensions: <String>['jpg', 'jpeg', 'png', 'webp'],
      );
      final file = await openFile(acceptedTypeGroups: <XTypeGroup>[typeGroup]);
      if (file != null) {
        final bytes = await file.readAsBytes();
        final base64Str = base64Encode(bytes);
        final ext = file.name.split('.').last.toLowerCase();
        final mimeType = (ext == 'png') ? 'image/png' : 'image/jpeg';
        setState(() {
          _selectedImageBase64 = 'data:$mimeType;base64,$base64Str';
          _selectedImageName = file.name;
        });
      }
    } catch (err) {
      debugPrint('file_selector pick failed: $err');
    }
  }

  void _showImageSourceModal() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt, color: Color(0xFF0F1F3D)),
              title: const Text('Take a Photo (Camera)'),
              subtitle: const Text('Capture with device camera'),
              onTap: () {
                Navigator.pop(ctx);
                _pickImageFromSource(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library, color: Color(0xFF0F1F3D)),
              title: const Text('Choose from Gallery / Files'),
              subtitle: const Text('Select a photo from device storage'),
              onTap: () {
                Navigator.pop(ctx);
                _pickImageFromSource(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Handle Report Submission with Dual-Sync and AI Match Search
  Future<void> _handleReportSubmit() async {
    if (!_isFormValid) return;

    setState(() => _isSubmitting = true);

    final title = _reportTitleController.text.trim();
    final location = _reportLocationController.text.trim();
    final contact = _reportContactController.text.trim();
    final desc = _reportDescController.text.trim();
    final date = _reportDateController.text.trim();
    final image = (_reportType == LostItemType.lost && _noImageForLost)
        ? kLostPlaceholderImageBase64
        : _selectedImageBase64!;
    final itemTypeStr = _reportType == LostItemType.lost ? 'Lost' : 'Found';
    final targetMatchStr = _reportType == LostItemType.lost ? 'Found' : 'Lost';

    try {
      // Step 1: Dual-sync to RDS (lost_found_items + lost_found_images) & Firestore collection 'lost_found_items'
      final assignedId = await FirebaseRealtimeService.createLostFoundItem(
        userId: widget.user.id,
        itemType: itemTypeStr,
        title: title,
        category: _reportCategory,
        description: desc,
        location: location,
        dateReported: date,
        image: image,
        status: 'Pending',
        authorName: widget.user.name,
        contact: contact,
      );

      if (assignedId == null || assignedId.isEmpty) {
        if (!mounted) return;
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to publish post. Please check your network connection and try again.'),
            backgroundColor: Color(0xFFDC2626),
          ),
        );
        return;
      }

      final now = DateTime.now();
      final nowStr = now.toString().substring(0, 19);
      final newItem = LostItem(
        id: assignedId,
        type: _reportType,
        title: title,
        description: desc,
        location: location,
        date: date,
        createdAt: now,
        createdAtStr: nowStr,
        contact: contact,
        author: widget.user.name,
        category: _reportCategory,
        images: [image],
        status: 'Pending',
      );

      // Only pure campus administrator (e.g. ID starting with 'A' like A0001, but NOT staff) creates view-only official admin posts.
      // Staff lost and found post is NOT an Admin post published; staff will show AI similar items for select and post like a student!
      final isPureAdmin = (widget.user.id.toUpperCase().startsWith('A') ||
              (widget.user.permissions ?? '').toUpperCase().contains('ADMIN')) &&
          !widget.user.isStaff;
      if (isPureAdmin) {
        if (!mounted) return;
        setState(() => _isSubmitting = false);
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.shield_rounded, color: Color(0xFF7C3AED)),
                SizedBox(width: 8),
                Text('Admin Post Published'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'This official lost & found announcement has been published to the campus directory.',
                  style: TextStyle(fontSize: 14, color: Color(0xFF0F1F3D)),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F3FF),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFDDD6FE)),
                  ),
                  child: const Text(
                    'Campus users will see this as a view-only record with contact admin@tarc.edu.my. This post will be automatically hidden after 30 days.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF5B21B6), height: 1.4),
                  ),
                ),
              ],
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7C3AED),
                  foregroundColor: Colors.white,
                ),
                child: const Text('View Directory'),
              ),
            ],
          ),
        );
        _resetFormAndReturn();
        return;
      }

      // Step 2: Trigger AI Visual Search (ResNet50) or Text Matching (No Image)
      List<AiMatchResult> aiMatches = [];
      if (_reportType == LostItemType.lost && _noImageForLost) {
        // AI Matching for no-image lost posts:
        // Use text, keyword, and category matching against active Found items in the directory
        aiMatches = _findTextAiMatches(
          title: title,
          category: _reportCategory,
          location: location,
        );
      } else {
        try {
          aiMatches = await ApiService.searchLostFoundAiMatches(
            imageBase64: image,
            targetType: targetMatchStr,
            threshold: 0.50,
          );
        } catch (aiErr) {
          debugPrint('AI Visual Match Notice: $aiErr');
        }
      }

      if (!mounted) return;

      setState(() {
        _isSubmitting = false;
        _newSavedItem = newItem;
      });

      // Step 3: Present Match Results if any, otherwise inform user
      if (aiMatches.isNotEmpty) {
        setState(() {
          _aiMatchResults = aiMatches;
          _viewMode = 'match';
        });
      } else {
        await _showNoMatchesDialog(assignedId);
        _resetFormAndReturn();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Submission error: $e')),
        );
      }
    }
  }

  String _stemWord(String word) {
    String w = word.toLowerCase().trim();
    if (w.endsWith('ies') && w.length > 4) return '${w.substring(0, w.length - 3)}y';
    if (w.endsWith('es') && w.length > 4) return w.substring(0, w.length - 2);
    if (w.endsWith('s') && !w.endsWith('ss') && w.length > 3) return w.substring(0, w.length - 1);
    return w;
  }

  String _getSynonymCluster(String rawWord) {
    final w = _stemWord(rawWord);
    const clusters = {
      // Audio
      'earphone': 'audio',
      'headphone': 'audio',
      'earbud': 'audio',
      'airpod': 'audio',
      'headset': 'audio',
      'ear': 'audio',
      // Wallet
      'wallet': 'wallet',
      'purse': 'wallet',
      'pouch': 'wallet',
      'billfold': 'wallet',
      // Computer
      'laptop': 'computer',
      'notebook': 'computer',
      'macbook': 'computer',
      'ipad': 'computer',
      'tablet': 'computer',
      // Phone
      'phone': 'phone',
      'handphone': 'phone',
      'smartphone': 'phone',
      'iphone': 'phone',
      'samsung': 'phone',
      // Charging
      'charger': 'power',
      'cable': 'power',
      'adapter': 'power',
      'powerbank': 'power',
      'wire': 'power',
      // Drinkware
      'bottle': 'bottle',
      'tumbler': 'bottle',
      'flask': 'bottle',
      'thermos': 'bottle',
      'cup': 'bottle',
      'mug': 'bottle',
      // Keys
      'key': 'keys',
      'keychain': 'keys',
      // Cards
      'card': 'card',
      'matric': 'card',
      'id': 'card',
      'ic': 'card',
      // Eyewear
      'glass': 'glasses',
      'glasses': 'glasses',
      'spectacle': 'glasses',
      'spectacles': 'glasses',
      'sunglass': 'glasses',
      'sunglasses': 'glasses',
      // Calculator
      'calculator': 'calc',
      'casio': 'calc',
      // Umbrella
      'umbrella': 'umbrella',
      'parasol': 'umbrella',
    };
    return clusters[w] ?? clusters[rawWord.toLowerCase()] ?? '';
  }

  bool _categoriesMatch(String c1, String c2) {
    final clean1 = c1.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final clean2 = c2.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (clean1 == clean2) return true;
    final s1 = clean1.endsWith('s') ? clean1.substring(0, clean1.length - 1) : clean1;
    final s2 = clean2.endsWith('s') ? clean2.substring(0, clean2.length - 1) : clean2;
    return s1 == s2 || clean1.contains(clean2) || clean2.contains(clean1);
  }

  List<AiMatchResult> _findTextAiMatches({
    required String title,
    required String category,
    required String location,
  }) {
    final List<AiMatchResult> results = [];
    final Set<String> searchWords = title
        .toLowerCase()
        .split(RegExp(r'[^a-zA-Z0-9]+'))
        .where((t) => t.length >= 2)
        .toSet();
    final Set<String> searchStems = searchWords.map(_stemWord).toSet();
    final Set<String> searchSynonyms = searchWords.map(_getSynonymCluster).where((s) => s.isNotEmpty).toSet();

    final locLower = location.toLowerCase().trim();

    // Do NOT filter out items authored by the user during match preview
    final foundItems = _activeItems.where((i) => i.isFound && !i.isClosed).toList();

    for (final item in foundItems) {
      double score = 0.0;
      final itemWords = item.title
          .toLowerCase()
          .split(RegExp(r'[^a-zA-Z0-9]+'))
          .where((t) => t.length >= 2)
          .toSet();
      final itemStems = itemWords.map(_stemWord).toSet();
      final itemSynonyms = itemWords.map(_getSynonymCluster).where((s) => s.isNotEmpty).toSet();

      // 1. Exact Stem match (e.g., earphone <-> earphones)
      final commonStems = searchStems.intersection(itemStems);
      final hasExactStemMatch = commonStems.isNotEmpty;

      // 2. Synonym match (e.g., earphone <-> earbuds / headphones / airpods)
      final commonSynonyms = searchSynonyms.intersection(itemSynonyms);
      final hasSynonymMatch = commonSynonyms.isNotEmpty;

      // 3. Substring containment match (e.g., "earphone" in "Sony Earphones Bluetooth")
      bool hasSubstringMatch = false;
      for (final sw in searchWords) {
        if (sw.length >= 3 && item.title.toLowerCase().contains(sw)) {
          hasSubstringMatch = true;
          break;
        }
      }
      for (final iw in itemWords) {
        if (iw.length >= 3 && title.toLowerCase().contains(iw)) {
          hasSubstringMatch = true;
          break;
        }
      }

      // Title Score Calculation
      if (hasExactStemMatch) {
        score += 0.60;
      } else if (hasSynonymMatch) {
        score += 0.55;
      } else if (hasSubstringMatch) {
        score += 0.45;
      }

      // Category matching
      final catMatch = _categoriesMatch(category, item.category);
      if (catMatch) {
        score += 0.30;
      }

      // Location matching
      if (locLower.isNotEmpty && item.location.toLowerCase().contains(locLower)) {
        score += 0.10;
      }

      // If keywords or synonyms matched, ensure minimum 65% match score
      if ((hasExactStemMatch || hasSynonymMatch || hasSubstringMatch) && score < 0.65) {
        score = 0.65;
      }

      if (score >= 0.35) {
        final clampedScore = score.clamp(0.0, 0.99);
        final pctNum = clampedScore * 100;
        final verdict = pctNum >= 80 ? 'High Match' : (pctNum >= 65 ? 'Potential Match' : 'Moderate Match');
        results.add(AiMatchResult(
          itemId: item.id,
          title: item.title,
          category: item.category,
          location: item.location,
          dateReported: item.date,
          imageUrl: (item.images != null && item.images!.isNotEmpty) ? item.images!.first : null,
          similarityScore: clampedScore,
          similarityPercentage: '${pctNum.toStringAsFixed(1)}%',
          percentageNum: pctNum,
          matchVerdict: verdict,
          rank: 0,
          rawItem: {
            'item_id': item.id,
            'title': item.title,
            'category': item.category,
            'location': item.location,
            'date_reported': item.date,
            'description': item.description,
            'user_id': item.userId ?? item.contact,
            'user_name': item.author,
            'status': item.status,
            'image_url': (item.images != null && item.images!.isNotEmpty) ? item.images!.first : null,
          },
        ));
      }
    }

    results.sort((a, b) => b.percentageNum.compareTo(a.percentageNum));
    for (int idx = 0; idx < results.length; idx++) {
      results[idx] = AiMatchResult(
        itemId: results[idx].itemId,
        title: results[idx].title,
        category: results[idx].category,
        location: results[idx].location,
        dateReported: results[idx].dateReported,
        imageUrl: results[idx].imageUrl,
        similarityScore: results[idx].similarityScore,
        similarityPercentage: results[idx].similarityPercentage,
        percentageNum: results[idx].percentageNum,
        matchVerdict: results[idx].matchVerdict,
        rank: idx + 1,
        rawItem: results[idx].rawItem,
      );
    }
    return results;
  }

  Future<void> _showNoMatchesDialog(String itemId) async {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: const [
              Icon(Icons.check_circle, color: Color(0xFF16A34A)),
              SizedBox(width: 8),
              Text('Report Submitted'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your ${_reportType == LostItemType.lost ? "Lost" : "Found"} report has been successfully recorded on AWS RDS and Firestore!',
                style: const TextStyle(fontSize: 14, color: Color(0xFF0F1F3D)),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, size: 20, color: Color(0xFF64748B)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Item ID: $itemId\nStatus: Pending (No instant AI photo match found right now. You will be notified when a matching item is turned in.)',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: widget.theme.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('View Campus Directory'),
            ),
          ],
        );
      },
    );
  }

  /// When user confirms an AI match
  Future<void> _handleSelectAiMatch(AiMatchResult match) async {
    if (_newSavedItem == null) return;

    final candidateItem = _activeItems.where((x) => x.id == match.itemId).firstOrNull;
    if (candidateItem != null && _areSameAuthor(_newSavedItem!, candidateItem)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFFDC2626),
            content: Text('Cannot link lost and found posts belonging to the same author.'),
          ),
        );
      }
      return;
    }

    const myStatus = 'Potential Match';
    const otherStatus = 'Potential Match';

    // Update in RDS and Firestore
    await FirebaseRealtimeService.updateLostFoundItemStatus(
      itemId: _newSavedItem!.id,
      status: myStatus,
      matchedItemId: match.itemId,
      otherItemId: match.itemId,
      otherStatus: otherStatus,
      similarityScore: match.similarityScore,
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF16A34A),
          content: Text('Match linked! Both parties will be notified for item ${match.itemId}.'),
        ),
      );
    }

    _resetFormAndReturn();
  }

  void _handleProceedWithoutMatch() {
    final targetItem = _newSavedItem;
    _reportTitleController.clear();
    _reportLocationController.clear();
    _reportDateController.text = DateTime.now().toIso8601String().split('T').first;
    final userEmail = (widget.user.email != null && widget.user.email!.isNotEmpty)
        ? widget.user.email!
        : (widget.user.id.contains('@') ? widget.user.id : '${widget.user.id}@student.tarc.edu.my');
    _reportContactController.text = userEmail;
    _reportDescController.clear();

    setState(() {
      _selectedImageBase64 = null;
      _selectedImageName = null;
      _noImageForLost = false;
      _aiMatchResults = [];
      _newSavedItem = null;
      if (targetItem != null) {
        _selectedItem = targetItem;
        _viewMode = 'detail';
      } else {
        _selectedItem = null;
        _viewMode = 'list';
      }
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Returned to post details.')),
      );
    }
    _fetchItems();
  }

  void _resetFormAndReturn() {
    _reportTitleController.clear();
    _reportLocationController.clear();
    _reportDateController.text = DateTime.now().toIso8601String().split('T').first;
    final userEmail = (widget.user.email != null && widget.user.email!.isNotEmpty)
        ? widget.user.email!
        : (widget.user.id.contains('@') ? widget.user.id : '${widget.user.id}@student.tarc.edu.my');
    _reportContactController.text = userEmail;
    _reportDescController.clear();
    setState(() {
      _selectedImageBase64 = null;
      _selectedImageName = null;
      _noImageForLost = false;
      _newSavedItem = null;
      _aiMatchResults = [];
      _selectedItem = null;
      _viewMode = 'list';
    });
    _fetchItems();
  }

  /// Run AI matching for an existing lost post to search for current similar found items
  Future<void> _runAiMatchForExistingLostItem(LostItem item) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 20)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              CircularProgressIndicator(color: Color(0xFF16A34A)),
              SizedBox(height: 18),
              Text(
                'AI Searching for Similar Found Items...',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF0F1F3D)),
              ),
              SizedBox(height: 6),
              Text(
                'Comparing against active items in campus directory',
                style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      ),
    );

    List<AiMatchResult> aiMatches = [];

    try {
      // 1. Text & keyword matching
      final textMatches = _findTextAiMatches(
        title: item.title,
        category: item.category,
        location: item.location,
      );

      // 2. Visual AI matching if image exists
      List<AiMatchResult> visualMatches = [];
      final firstImage = (item.images != null && item.images!.isNotEmpty)
          ? item.images!.first
          : null;

      if (firstImage != null && firstImage.isNotEmpty) {
        try {
          visualMatches = await ApiService.searchLostFoundAiMatches(
            imageBase64: firstImage,
            targetType: 'Found',
            threshold: 0.40,
          );
        } catch (aiErr) {
          debugPrint('Visual AI match check notice: $aiErr');
        }
      }

      // Merge results prioritizing highest percentage
      final Map<String, AiMatchResult> merged = {};
      for (final m in visualMatches) {
        merged[m.itemId] = m;
      }
      for (final m in textMatches) {
        if (!merged.containsKey(m.itemId) || (m.percentageNum > merged[m.itemId]!.percentageNum)) {
          merged[m.itemId] = m;
        }
      }

      aiMatches = merged.values.where((m) => m.itemId != item.id).toList();
      aiMatches.sort((a, b) => b.percentageNum.compareTo(a.percentageNum));

      for (int i = 0; i < aiMatches.length; i++) {
        aiMatches[i] = AiMatchResult(
          itemId: aiMatches[i].itemId,
          title: aiMatches[i].title,
          category: aiMatches[i].category,
          location: aiMatches[i].location,
          dateReported: aiMatches[i].dateReported,
          imageUrl: aiMatches[i].imageUrl,
          similarityScore: aiMatches[i].similarityScore,
          similarityPercentage: aiMatches[i].similarityPercentage,
          percentageNum: aiMatches[i].percentageNum,
          matchVerdict: aiMatches[i].matchVerdict,
          rank: i + 1,
          rawItem: aiMatches[i].rawItem,
        );
      }
    } catch (e) {
      debugPrint('Error running AI match check: $e');
    }

    if (mounted) {
      Navigator.of(context, rootNavigator: true).pop(); // dismiss loading dialog

      if (aiMatches.isNotEmpty) {
        setState(() {
          _newSavedItem = item;
          _reportType = LostItemType.lost;
          _aiMatchResults = aiMatches;
          _selectedItem = null;
          _viewMode = 'match';
        });
      } else {
        await _showNoSimilarFoundDialog(item.title);
      }
    }
  }

  Future<void> _showNoSimilarFoundDialog(String title) async {
    return showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: const [
              Icon(Icons.search_off_rounded, color: Color(0xFFEAB308), size: 24),
              SizedBox(width: 8),
              Text(
                'No Similar Items Found',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF0F1F3D)),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'AI scanned all active found items in the campus directory using visual & keyword matching, but did not find any matching items for "$title" at this time.',
                style: const TextStyle(fontSize: 13, color: Color(0xFF334155), height: 1.4),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: const [
                    Icon(Icons.tips_and_updates_outlined, size: 18, color: Color(0xFF64748B)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'You can tap "Check Similar" again at any time as new found items are turned in by students and staff.',
                        style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F1F3D),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildAdminBadge({bool large = false}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 10 : 8, vertical: large ? 4 : 2.5),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF6D28D9), Color(0xFF8B5CF6)],
        ),
        borderRadius: BorderRadius.circular(5),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6D28D9).withValues(alpha: 0.25),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shield_rounded, color: Colors.white, size: large ? 13 : 11),
          const SizedBox(width: 4),
          Text(
            'Admin',
            style: TextStyle(
              fontSize: large ? 11 : 10,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(LostItem item) {
    if (item.isAdminPost) {
      return _buildAdminBadge();
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: item.statusBgColor,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: item.statusBorderColor, width: 0.8),
      ),
      child: Text(
        item.status,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: item.statusTextColor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final myPostCount = _activeItems.where((i) => _isAuthor(i)).length;
    final unreadChatCount = _unreadChatMessagesCount;

    final matchingItems = _activeItems.where((i) {
      // 0. Admin posts are view-only and automatically hidden after 30 days
      if (i.isAdminPost && i.isExpiredAdminPost) return false;

      // 1. My Posts filter
      if (_showOnlyMyPosts && !_isAuthor(i)) return false;

      // 2. Type filter (all, lost, found)
      if (_filterType == 'lost' && !i.isLost) return false;
      if (_filterType == 'found' && !i.isFound) return false;

      // 3. Search query
      final q = _searchQuery.toLowerCase().trim();
      if (q.isNotEmpty) {
        final match = i.title.toLowerCase().contains(q) ||
            i.description.toLowerCase().contains(q) ||
            i.location.toLowerCase().contains(q) ||
            i.id.toLowerCase().contains(q);
        if (!match) return false;
      }

      // 4. Status filter (Admin posts show data only with no lifecycle stages)
      final s = i.status.toLowerCase().trim();
      if (_selectedStatusFilter == 'open') {
        if (!i.isAdminPost && (i.isClosed || s.contains('match') || s.contains('claim'))) return false;
      } else if (_selectedStatusFilter == 'potential') {
        if (i.isAdminPost || !s.contains('potential')) return false;
      } else if (_selectedStatusFilter == 'matched') {
        if (i.isAdminPost || s != 'matched') return false;
      } else if (_selectedStatusFilter == 'pending_claim') {
        if (i.isAdminPost || (s != 'pending claim' && s != 'pending_claim')) return false;
      } else if (_selectedStatusFilter == 'closed') {
        if (i.isAdminPost || !i.isClosed) return false;
      }

      // 5. Category filter
      if (_selectedCategoryFilter != 'all') {
        if (i.category.toLowerCase() != _selectedCategoryFilter.toLowerCase()) return false;
      }

      return true;
    }).toList();

    // Separate active and closed posts
    final activePosts = matchingItems.where((i) => !i.isClosed).toList();
    final closedPosts = matchingItems.where((i) => i.isClosed).toList();

    // Sort active posts by date descending (current date on top)
    activePosts.sort(_compareItemsDate);

    // Sort closed posts by date descending
    closedPosts.sort(_compareItemsDate);

    // Active posts display first; closed posts display AFTER all active posts
    final displayItems = [...activePosts, ...closedPosts];

    return PopScope(
      canPop: _viewMode == 'list',
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_viewMode != 'list') {
          setState(() {
            _selectedItem = null;
            _viewMode = 'list';
          });
        }
      },
      child: RefreshIndicator(
        onRefresh: _fetchItems,
        child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(
          horizontal: MediaQuery.of(context).size.width < 500 ? 12 : 20,
          vertical: 20,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ─── MODE: LIST VIEW ─────────────────────────────────────
                if (_viewMode == 'list') ...[
                  // Header & Submit Button (Responsive for Phone & Tablet)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isCompact = constraints.maxWidth < 600;

                      final titleWidget = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'CAMPUS SERVICES',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF94A3B8),
                              letterSpacing: 1,
                              fontFamily: 'monospace',
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Lost & Found',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F1F3D),
                              letterSpacing: -0.5,
                            ),
                          ),
                        ],
                      );

                      final myPostsWidget = Tooltip(
                        message: _showOnlyMyPosts
                            ? 'Showing your posts (tap to show all)'
                            : 'Filter to your posts',
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _showOnlyMyPosts = !_showOnlyMyPosts;
                            });
                          },
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: _showOnlyMyPosts
                                  ? widget.theme.primary
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: _showOnlyMyPosts
                                    ? widget.theme.primary
                                    : const Color(0xFFCBD5E1),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _showOnlyMyPosts
                                      ? Icons.person_rounded
                                      : Icons.person_outline_rounded,
                                  size: 15,
                                  color: _showOnlyMyPosts
                                      ? Colors.white
                                      : const Color(0xFF475569),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'My Posts ($myPostCount)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: _showOnlyMyPosts
                                        ? Colors.white
                                        : const Color(0xFF475569),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );

                      final actionIconsWidget = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Match Conversations Chat Icon Button
                          Container(
                            margin: const EdgeInsets.only(right: 8),
                            height: 40,
                            width: 40,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: unreadChatCount > 0
                                    ? widget.theme.primary
                                    : const Color(0xFFD4C9B4),
                              ),
                            ),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Center(
                                  child: IconButton(
                                    onPressed: _showMatchConversationsDialog,
                                    icon: Icon(
                                      unreadChatCount > 0
                                          ? Icons.forum_rounded
                                          : Icons.forum_outlined,
                                      color: unreadChatCount > 0
                                          ? widget.theme.primary
                                          : const Color(0xFF64748B),
                                      size: 20,
                                    ),
                                    padding: EdgeInsets.zero,
                                    tooltip: 'Match Conversations & Chat History',
                                  ),
                                ),
                                if (unreadChatCount > 0)
                                  Positioned(
                                    top: 4,
                                    right: 4,
                                    child: Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: const BoxDecoration(
                                        color: Color(0xFF2563EB),
                                        shape: BoxShape.circle,
                                      ),
                                      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                                      child: Text(
                                        '$unreadChatCount',
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),

                          // Notification Bell Button
                          Container(
                            height: 40,
                            width: 40,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFD4C9B4)),
                            ),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Center(
                                  child: IconButton(
                                    onPressed: _showLostFoundNotificationsDialog,
                                    icon: Icon(
                                      _unreadNotifCount > 0
                                          ? Icons.notifications_active_rounded
                                          : Icons.notifications_outlined,
                                      color: _unreadNotifCount > 0
                                          ? widget.theme.primary
                                          : const Color(0xFF64748B),
                                      size: 20,
                                    ),
                                    padding: EdgeInsets.zero,
                                    tooltip: 'Post Updates & Match Notifications',
                                  ),
                                ),
                                if (_unreadNotifCount > 0)
                                  Positioned(
                                    top: 4,
                                    right: 4,
                                    child: Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: const BoxDecoration(
                                        color: Color(0xFFDC2626),
                                        shape: BoxShape.circle,
                                      ),
                                      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                                      child: Text(
                                        '$_unreadNotifCount',
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      );

                      final submitReportButtonWidget = ElevatedButton.icon(
                        onPressed: () => setState(() => _viewMode = 'report'),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Submit Report'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: widget.theme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      );

                      if (isCompact) {
                        // Compact Phone Layout: 2 responsive rows, never overflows
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                titleWidget,
                                actionIconsWidget,
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                myPostsWidget,
                                submitReportButtonWidget,
                              ],
                            ),
                          ],
                        );
                      }

                      // Tablet / Desktop Layout: Single spacious horizontal row
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              titleWidget,
                              const SizedBox(width: 14),
                              myPostsWidget,
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              actionIconsWidget,
                              const SizedBox(width: 10),
                              submitReportButtonWidget,
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 20),

                  // Search & Filter Row
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: (val) => setState(() => _searchQuery = val),
                          decoration: InputDecoration(
                            hintText: 'Search lost & found items...',
                            prefixIcon: const Icon(Icons.search, color: Color(0xFF94A3B8)),
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(color: Color(0xFFD4C9B4)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEDE6D6),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          children: ['all', 'lost', 'found'].map((t) {
                            final isSelected = _filterType == t;
                            return GestureDetector(
                              onTap: () => setState(() => _filterType = t),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected ? widget.theme.primary : Colors.transparent,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Text(
                                  t[0].toUpperCase() + t.substring(1),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: isSelected ? Colors.white : const Color(0xFF64748B),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Status Dropdown & Category Filter Chips Row (Styled like Forum)
                  Row(
                    children: [
                      // 1st: Status Dropdown
                      Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: _selectedStatusFilter != 'all' ? widget.theme.primary : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: _selectedStatusFilter != 'all' ? widget.theme.primary : const Color(0xFFD4C9B4),
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _selectedStatusFilter,
                            icon: Icon(
                              Icons.arrow_drop_down,
                              color: _selectedStatusFilter != 'all' ? Colors.white : const Color(0xFF64748B),
                              size: 20,
                            ),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: _selectedStatusFilter != 'all' ? Colors.white : const Color(0xFF0F1F3D),
                            ),
                            dropdownColor: Colors.white,
                            items: const [
                              DropdownMenuItem(value: 'all', child: Text('Status: All', style: TextStyle(color: Color(0xFF0F1F3D), fontSize: 13))),
                              DropdownMenuItem(value: 'open', child: Text('Open', style: TextStyle(color: Color(0xFF0F1F3D), fontSize: 13))),
                              DropdownMenuItem(value: 'potential', child: Text('Potential Match', style: TextStyle(color: Color(0xFF0F1F3D), fontSize: 13))),
                              DropdownMenuItem(value: 'matched', child: Text('Matched', style: TextStyle(color: Color(0xFF0F1F3D), fontSize: 13))),
                              DropdownMenuItem(value: 'pending_claim', child: Text('Pending Claim', style: TextStyle(color: Color(0xFF0F1F3D), fontSize: 13))),
                              DropdownMenuItem(value: 'closed', child: Text('Closed', style: TextStyle(color: Color(0xFF0F1F3D), fontSize: 13))),
                            ],
                            selectedItemBuilder: (BuildContext context) {
                              return [
                                Align(alignment: Alignment.centerLeft, child: Text('Status: All', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _selectedStatusFilter != 'all' ? Colors.white : const Color(0xFF0F1F3D)))),
                                Align(alignment: Alignment.centerLeft, child: Text('Status: Open', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _selectedStatusFilter != 'all' ? Colors.white : const Color(0xFF0F1F3D)))),
                                Align(alignment: Alignment.centerLeft, child: Text('Status: Potential Match', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _selectedStatusFilter != 'all' ? Colors.white : const Color(0xFF0F1F3D)))),
                                Align(alignment: Alignment.centerLeft, child: Text('Status: Matched', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _selectedStatusFilter != 'all' ? Colors.white : const Color(0xFF0F1F3D)))),
                                Align(alignment: Alignment.centerLeft, child: Text('Status: Pending Claim', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _selectedStatusFilter != 'all' ? Colors.white : const Color(0xFF0F1F3D)))),
                                Align(alignment: Alignment.centerLeft, child: Text('Status: Closed', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _selectedStatusFilter != 'all' ? Colors.white : const Color(0xFF0F1F3D)))),
                              ];
                            },
                            onChanged: (val) {
                              if (val != null) setState(() => _selectedStatusFilter = val);
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      // Followed by All Categories
                      Expanded(
                        child: SizedBox(
                          height: 38,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              _buildCategoryFilterChip('All Categories', 'all'),
                              ...kLostCategories.map((c) => _buildCategoryFilterChip(c, c)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  if (_isLoading)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(40),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else ...[
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 340,
                        mainAxisExtent: 390,
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 16,
                      ),
                      itemCount: displayItems.length,
                      itemBuilder: (context, idx) {
                        final item = displayItems[idx];
                        final bool isClosed = item.isClosed;
                        return Card(
                          color: isClosed ? const Color(0xFFEFF6FF) : Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: isClosed ? const Color(0xFF93C5FD) : const Color(0xFFD4C9B4),
                              width: isClosed ? 1.4 : 1.0,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          elevation: 0,
                          child: InkWell(
                            onTap: () {
                              setState(() {
                                _selectedItem = item;
                                _viewMode = 'detail';
                              });
                            },
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Stack(
                                  children: [
                                    if (item.images != null && item.images!.isNotEmpty && item.images!.first.isNotEmpty)
                                      SizedBox(
                                        height: 150,
                                        width: double.infinity,
                                        child: buildSafeImage(
                                          item.images!.first,
                                          fit: BoxFit.cover,
                                        ),
                                      )
                                    else if (item.isLost)
                                      SizedBox(
                                        height: 150,
                                        width: double.infinity,
                                        child: buildSafeImage(
                                          kLostPlaceholderImageBase64,
                                          fit: BoxFit.cover,
                                        ),
                                      )
                                    else
                                      Container(
                                        height: 100,
                                        color: isClosed ? const Color(0xFFDBEAFE) : const Color(0xFFFAF8F5),
                                        alignment: Alignment.center,
                                        child: Icon(
                                          item.isLost ? Icons.search_off : Icons.check_circle_outline,
                                          color: isClosed ? const Color(0xFF3B82F6) : const Color(0xFF94A3B8),
                                          size: 36,
                                        ),
                                      ),
                                    if (isClosed)
                                      Positioned(
                                        bottom: 0,
                                        left: 0,
                                        right: 0,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                                          color: const Color(0xCC1E40AF),
                                          child: const Row(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              Icon(Icons.check_circle, color: Colors.white, size: 12),
                                              SizedBox(width: 4),
                                              Text(
                                                'CASE RESOLVED / CLAIMED',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 0.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: isClosed
                                                  ? const Color(0xFFBFDBFE)
                                                  : (item.isLost ? const Color(0xFFFEE2E2) : const Color(0xFFDCFCE7)),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              item.type.name.toUpperCase(),
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: isClosed
                                                    ? const Color(0xFF1E40AF)
                                                    : (item.isLost ? const Color(0xFF991B1B) : const Color(0xFF166534)),
                                              ),
                                            ),
                                          ),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              _buildStatusBadge(item),
                                              if (_canDeleteItem(item)) ...[
                                                const SizedBox(width: 4),
                                                InkWell(
                                                  onTap: () => _confirmDeleteItem(item),
                                                  borderRadius: BorderRadius.circular(4),
                                                  child: Container(
                                                    padding: const EdgeInsets.all(3),
                                                    decoration: BoxDecoration(
                                                      color: const Color(0xFFFEE2E2),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: const Icon(
                                                      Icons.delete_outline,
                                                      size: 13,
                                                      color: Color(0xFFDC2626),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        item.title,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: isClosed ? const Color(0xFF1E3A8A) : const Color(0xFF0F1F3D),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        item.description,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: isClosed ? const Color(0xFF2563EB) : const Color(0xFF64748B),
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: isClosed ? const Color(0xFFDBEAFE) : const Color(0xFFF1F5F9),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          item.category,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: isClosed ? const Color(0xFF1D4ED8) : const Color(0xFF475569),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Divider(height: 1, color: isClosed ? const Color(0xFFBFDBFE) : const Color(0xFFF0EBE1)),
                                      const SizedBox(height: 8),
                                      Text(
                                        '📍 ${item.location}',
                                        style: TextStyle(fontSize: 11, color: isClosed ? const Color(0xFF1E40AF) : const Color(0xFF475569)),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        '📅 ${item.formattedDateTime}',
                                        style: TextStyle(fontSize: 11, color: isClosed ? const Color(0xFF1E40AF) : const Color(0xFF475569)),
                                      ),
                                      Row(
                                        children: [
                                          Icon(item.isAdminPost ? Icons.admin_panel_settings_outlined : Icons.email_outlined, size: 12, color: item.isAdminPost ? const Color(0xFF7C3AED) : (isClosed ? const Color(0xFF2563EB) : const Color(0xFF64748B))),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              item.isAdminPost ? 'Please contact admin@tarc.edu.my' : item.contact,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: item.isAdminPost ? FontWeight.w600 : FontWeight.normal,
                                                color: item.isAdminPost ? const Color(0xFF6D28D9) : (isClosed ? const Color(0xFF1E40AF) : const Color(0xFF475569)),
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (!item.isAdminPost &&
                                          item.isFound &&
                                          !_isStrictAuthor(item) &&
                                          !['matched', 'pending claim', 'pending_claim', 'closed', 'claimed', 'returned'].contains(item.status.toLowerCase())) ...[
                                        const SizedBox(height: 8),
                                        SizedBox(
                                          width: double.infinity,
                                          child: InkWell(
                                            onTap: () => _handleThisIsMine(item),
                                            borderRadius: BorderRadius.circular(6),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF0F1F3D),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: const Row(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                children: [
                                                  Icon(Icons.front_hand_outlined, size: 12, color: Colors.white),
                                                  SizedBox(width: 5),
                                                  Text(
                                                    "That's Mine",
                                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (item.isLost &&
                                          _isStrictAuthor(item) &&
                                          !['matched', 'pending claim', 'pending_claim', 'closed', 'claimed', 'returned'].contains(item.status.toLowerCase()) &&
                                          (item.matchedItemId == null || item.matchedItemId!.isEmpty)) ...[
                                        const SizedBox(height: 8),
                                        SizedBox(
                                          width: double.infinity,
                                          child: InkWell(
                                            onTap: () => _runAiMatchForExistingLostItem(item),
                                            borderRadius: BorderRadius.circular(6),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF16A34A),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: const Row(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                children: [
                                                  Icon(Icons.auto_awesome, size: 12, color: Colors.white),
                                                  SizedBox(width: 5),
                                                  Text(
                                                    "Check Similar",
                                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    if (displayItems.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(40),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFD4C9B4)),
                        ),
                        child: const Center(
                          child: Text(
                            'No lost & found items recorded.',
                            style: TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                  ],
                ],

                // ─── MODE: REPORT SUBMISSION FORM ────────────────────────
                if (_viewMode == 'report') ...[
                  TextButton.icon(
                    onPressed: () => setState(() => _viewMode = 'list'),
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const Text('Cancel Report'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF64748B),
                      padding: EdgeInsets.zero,
                    ),
                  ),
                  const SizedBox(height: 16),

                  Container(
                    padding: const EdgeInsets.all(28),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFD4C9B4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Submit Lost & Found Report',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F1F3D),
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'All fields and 1 item photo are required. AI will visually analyze your photo against existing records upon submission.',
                          style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                        ),
                        const SizedBox(height: 20),

                        // Report Type Tabs
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () => setState(() => _reportType = LostItemType.lost),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _reportType == LostItemType.lost
                                      ? widget.theme.primaryLight
                                      : Colors.white,
                                  foregroundColor: _reportType == LostItemType.lost
                                      ? widget.theme.primary
                                      : const Color(0xFF64748B),
                                  side: BorderSide(
                                    color: _reportType == LostItemType.lost
                                        ? widget.theme.primary
                                        : const Color(0xFFD4C9B4),
                                    width: _reportType == LostItemType.lost ? 2 : 1,
                                  ),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                                child: const Text('I Lost Something', style: TextStyle(fontWeight: FontWeight.w700)),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () => setState(() {
                                  _reportType = LostItemType.found;
                                  _noImageForLost = false;
                                }),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _reportType == LostItemType.found
                                      ? widget.theme.primaryLight
                                      : Colors.white,
                                  foregroundColor: _reportType == LostItemType.found
                                      ? widget.theme.primary
                                      : const Color(0xFF64748B),
                                  side: BorderSide(
                                    color: _reportType == LostItemType.found
                                        ? widget.theme.primary
                                        : const Color(0xFFD4C9B4),
                                    width: _reportType == LostItemType.found ? 2 : 1,
                                  ),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                                child: const Text('I Found Something', style: TextStyle(fontWeight: FontWeight.w700)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),

                        // Category Dropdown
                        const Text(
                          'CATEGORY *',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF64748B),
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<String>(
                          initialValue: _reportCategory,
                          items: kLostCategories.map((c) {
                            return DropdownMenuItem<String>(
                              value: c,
                              child: Text(c, style: const TextStyle(fontSize: 13)),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _reportCategory = val);
                            }
                          },
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(color: Color(0xFFD4C9B4)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Item Title
                        Row(
                          children: [
                            const Text(
                              'ITEM TITLE',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: _reportTitleController.text.trim().isNotEmpty ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                _reportTitleController.text.trim().isNotEmpty ? 'Filled' : '* Required',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: _reportTitleController.text.trim().isNotEmpty ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _reportTitleController,
                          decoration: InputDecoration(
                            hintText: 'e.g. Black Leather Wallet or Blue Hydro Flask',
                            hintStyle: const TextStyle(fontSize: 13),
                            filled: true,
                            fillColor: _reportTitleController.text.trim().isNotEmpty ? Colors.white : const Color(0xFFFFF1F2),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: _reportTitleController.text.trim().isNotEmpty ? const Color(0xFFD4C9B4) : const Color(0xFFEF4444),
                                width: _reportTitleController.text.trim().isNotEmpty ? 1.0 : 1.5,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: _reportTitleController.text.trim().isNotEmpty ? const Color(0xFFD4C9B4) : const Color(0xFFEF4444),
                                width: _reportTitleController.text.trim().isNotEmpty ? 1.0 : 1.5,
                              ),
                            ),
                          ),
                        ),
                        if (_reportTitleController.text.trim().isEmpty) ...[
                          const SizedBox(height: 4),
                          const Row(
                            children: [
                              Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFDC2626)),
                              SizedBox(width: 4),
                              Text('Item title is required', style: TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ],
                        const SizedBox(height: 16),

                        // Location & Date Row
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Text(
                                        'LOCATION',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF64748B),
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: _reportLocationController.text.trim().isNotEmpty ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          _reportLocationController.text.trim().isNotEmpty ? 'Filled' : '* Required',
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                            color: _reportLocationController.text.trim().isNotEmpty ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  TextField(
                                    controller: _reportLocationController,
                                    decoration: InputDecoration(
                                      isDense: true,
                                      hintText: 'e.g. Library 2nd Floor or STEM-301',
                                      hintStyle: const TextStyle(fontSize: 13),
                                      filled: true,
                                      fillColor: _reportLocationController.text.trim().isNotEmpty ? Colors.white : const Color(0xFFFFF1F2),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(
                                          color: _reportLocationController.text.trim().isNotEmpty ? const Color(0xFFD4C9B4) : const Color(0xFFEF4444),
                                          width: _reportLocationController.text.trim().isNotEmpty ? 1.0 : 1.5,
                                        ),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(
                                          color: _reportLocationController.text.trim().isNotEmpty ? const Color(0xFFD4C9B4) : const Color(0xFFEF4444),
                                          width: _reportLocationController.text.trim().isNotEmpty ? 1.0 : 1.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (_reportLocationController.text.trim().isEmpty) ...[
                                    const SizedBox(height: 4),
                                    const Row(
                                      children: [
                                        Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFDC2626)),
                                        SizedBox(width: 4),
                                        Text('Location is required', style: TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
                                      ],
                                    ),
                                  ] else if (_reportDateController.text.trim().isEmpty) ...[
                                    const SizedBox(height: 20),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        _reportType == LostItemType.lost ? 'DATE LOST' : 'DATE FOUND',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF64748B),
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: _reportDateController.text.trim().isNotEmpty ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          _reportDateController.text.trim().isNotEmpty ? 'Filled' : '* Required',
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                            color: _reportDateController.text.trim().isNotEmpty ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  TextField(
                                    controller: _reportDateController,
                                    readOnly: true,
                                    onTap: () async {
                                      final now = DateTime.now();
                                      final today = DateTime(now.year, now.month, now.day);
                                      DateTime initial = today;
                                      if (_reportDateController.text.trim().isNotEmpty) {
                                        final parsed = DateTime.tryParse(_reportDateController.text.trim());
                                        if (parsed != null && !parsed.isAfter(today)) {
                                          initial = parsed;
                                        }
                                      }
                                      final pickedDate = await showDatePicker(
                                        context: context,
                                        initialDate: initial,
                                        firstDate: DateTime(2020),
                                        lastDate: today,
                                      );
                                      if (pickedDate != null) {
                                        _reportDateController.text = pickedDate.toIso8601String().split('T').first;
                                      }
                                    },
                                    decoration: InputDecoration(
                                      isDense: true,
                                      hintText: _reportType == LostItemType.lost ? 'Select date lost' : 'Select date found',
                                      hintStyle: const TextStyle(fontSize: 13),
                                      filled: true,
                                      fillColor: _reportDateController.text.trim().isNotEmpty ? Colors.white : const Color(0xFFFFF1F2),
                                      suffixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                                      suffixIcon: IconButton(
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                                        icon: const Icon(Icons.calendar_today, size: 18),
                                        onPressed: () async {
                                          final now = DateTime.now();
                                          final today = DateTime(now.year, now.month, now.day);
                                          DateTime initial = today;
                                          if (_reportDateController.text.trim().isNotEmpty) {
                                            final parsed = DateTime.tryParse(_reportDateController.text.trim());
                                            if (parsed != null && !parsed.isAfter(today)) {
                                              initial = parsed;
                                            }
                                          }
                                          final pickedDate = await showDatePicker(
                                            context: context,
                                            initialDate: initial,
                                            firstDate: DateTime(2020),
                                            lastDate: today,
                                          );
                                          if (pickedDate != null) {
                                            _reportDateController.text = pickedDate.toIso8601String().split('T').first;
                                          }
                                        },
                                      ),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(
                                          color: _reportDateController.text.trim().isNotEmpty ? const Color(0xFFD4C9B4) : const Color(0xFFEF4444),
                                          width: _reportDateController.text.trim().isNotEmpty ? 1.0 : 1.5,
                                        ),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(
                                          color: _reportDateController.text.trim().isNotEmpty ? const Color(0xFFD4C9B4) : const Color(0xFFEF4444),
                                          width: _reportDateController.text.trim().isNotEmpty ? 1.0 : 1.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (_reportDateController.text.trim().isEmpty) ...[
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        const Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFDC2626)),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${_reportType == LostItemType.lost ? "Date Lost" : "Date Found"} is required',
                                          style: const TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                                        ),
                                      ],
                                    ),
                                  ] else if (_reportLocationController.text.trim().isEmpty) ...[
                                    const SizedBox(height: 20),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Contact Details (Auto-filled with student email, locked)
                        Row(
                          children: const [
                            Text(
                              'CONTACT EMAIL *',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                                fontFamily: 'monospace',
                              ),
                            ),
                            SizedBox(width: 6),
                            Icon(Icons.lock_outline, size: 13, color: Color(0xFF94A3B8)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _reportContactController,
                          readOnly: true,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF334155),
                          ),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.email_outlined, size: 18, color: Color(0xFF64748B)),
                            suffixIcon: const Tooltip(
                              message: 'Automatically linked to your student account and cannot be modified',
                              child: Icon(Icons.lock_outline, size: 18, color: Color(0xFF94A3B8)),
                            ),
                            filled: true,
                            fillColor: const Color(0xFFF1F5F9),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Auto-filled with your student account email and locked for security.',
                          style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                        ),
                        const SizedBox(height: 16),

                        // Description
                        Row(
                          children: [
                            const Text(
                              'DESCRIPTION',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: _reportDescController.text.trim().isNotEmpty ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                _reportDescController.text.trim().isNotEmpty ? 'Filled' : '* Required',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: _reportDescController.text.trim().isNotEmpty ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _reportDescController,
                          maxLines: 3,
                          decoration: InputDecoration(
                            hintText: 'Provide distinguishing features (color, brand, scratches, stickers, contents)...',
                            hintStyle: const TextStyle(fontSize: 13),
                            filled: true,
                            fillColor: _reportDescController.text.trim().isNotEmpty ? Colors.white : const Color(0xFFFFF1F2),
                            contentPadding: const EdgeInsets.all(12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: _reportDescController.text.trim().isNotEmpty ? const Color(0xFFD4C9B4) : const Color(0xFFEF4444),
                                width: _reportDescController.text.trim().isNotEmpty ? 1.0 : 1.5,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: _reportDescController.text.trim().isNotEmpty ? const Color(0xFFD4C9B4) : const Color(0xFFEF4444),
                                width: _reportDescController.text.trim().isNotEmpty ? 1.0 : 1.5,
                              ),
                            ),
                          ),
                        ),
                        if (_reportDescController.text.trim().isEmpty) ...[
                          const SizedBox(height: 4),
                          const Row(
                            children: [
                              Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFDC2626)),
                              SizedBox(width: 4),
                              Text('Description is required', style: TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ],
                        const SizedBox(height: 16),

                        // ─── PHOTO UPLOAD (1 Image Required from Device or No Image for Lost) ───
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              (_reportType == LostItemType.lost && _noImageForLost)
                                  ? 'ITEM PHOTO (OPTIONAL FOR LOST)'
                                  : 'ITEM PHOTO (1 IMAGE REQUIRED) *',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                                fontFamily: 'monospace',
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_reportType == LostItemType.lost)
                                  InkWell(
                                    onTap: () {
                                      setState(() {
                                        _noImageForLost = !_noImageForLost;
                                        if (_noImageForLost) {
                                          _selectedImageBase64 = null;
                                          _selectedImageName = null;
                                        }
                                      });
                                    },
                                    borderRadius: BorderRadius.circular(16),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: _noImageForLost ? const Color(0xFFFEF2F2) : const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: _noImageForLost ? const Color(0xFFEF4444) : const Color(0xFFCBD5E1),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            _noImageForLost ? Icons.check_box : Icons.check_box_outline_blank,
                                            size: 15,
                                            color: _noImageForLost ? const Color(0xFFEF4444) : const Color(0xFF64748B),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'No Image',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.bold,
                                              color: _noImageForLost ? const Color(0xFFEF4444) : const Color(0xFF475569),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                if (_selectedImageBase64 != null) ...[
                                  const SizedBox(width: 8),
                                  TextButton.icon(
                                    onPressed: _showImageSourceModal,
                                    icon: const Icon(Icons.change_circle_outlined, size: 16),
                                    label: const Text('Change Photo', style: TextStyle(fontSize: 12)),
                                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),

                        if (_reportType == LostItemType.lost && _noImageForLost)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFAF8F5),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFFCA5A5)),
                            ),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 80,
                                    height: 80,
                                    child: buildSafeImage(kLostPlaceholderImageBase64, fit: BoxFit.cover),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: const [
                                      Text(
                                        'No Image Mode Active',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFFDC2626),
                                        ),
                                      ),
                                      SizedBox(height: 4),
                                      Text(
                                        'Standard "LOST" badge will be used. AI matching will match existing Found items by item name, category, and campus location.',
                                        style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (_selectedImageBase64 == null)
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              InkWell(
                                onTap: _showImageSourceModal,
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFF1F2),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: const Color(0xFFEF4444),
                                      style: BorderStyle.solid,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Container(
                                        width: 48,
                                        height: 48,
                                        decoration: const BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Color(0xFFFEE2E2),
                                        ),
                                        child: const Icon(
                                          Icons.add_a_photo_outlined,
                                          color: Color(0xFFDC2626),
                                          size: 24,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      const Text(
                                        'Upload 1 Photo from Device *',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF991B1B),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      const Text(
                                        'Take photo with camera or choose from gallery. Required for AI visual matching.',
                                        style: TextStyle(fontSize: 12, color: Color(0xFFDC2626)),
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Row(
                                children: [
                                  Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFDC2626)),
                                  SizedBox(width: 4),
                                  Text(
                                    '1 photo is required (or check "No Image" above for lost item)',
                                    style: TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ],
                          )
                        else
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFAF8F5),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFD4C9B4)),
                            ),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 80,
                                    height: 80,
                                    child: buildSafeImage(_selectedImageBase64!, fit: BoxFit.cover),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: const [
                                          Icon(Icons.check_circle, color: Color(0xFF16A34A), size: 16),
                                          SizedBox(width: 6),
                                          Text(
                                            'Photo Attached (1/1)',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF16A34A),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _selectedImageName ?? 'device_photo.jpg',
                                        style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      const Text(
                                        'Ready for AI visual search upon submission',
                                        style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Color(0xFFEF4444)),
                                  tooltip: 'Remove photo',
                                  onPressed: () {
                                    setState(() {
                                      _selectedImageBase64 = null;
                                      _selectedImageName = null;
                                    });
                                  },
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 24),

                        // Submit Button (Disabled when form is incomplete)
                        ElevatedButton(
                          onPressed: (_isFormValid && !_isSubmitting) ? _handleReportSubmit : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _isFormValid ? widget.theme.primary : const Color(0xFFCBD5E1),
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: const Color(0xFFE2E8F0),
                            disabledForegroundColor: const Color(0xFF94A3B8),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          child: _isSubmitting
                              ? const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                    ),
                                    SizedBox(width: 10),
                                    Text('Saving & Running AI Match Search...'),
                                  ],
                                )
                              : const Text(
                                  'Submit Report',
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                                ),
                        ),
                        if (!_isFormValid)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                              '⚠️ Please fill in all fields (Title, Category, Location, Date, Contact, Description, and 1 Photo) to submit.',
                              style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                              textAlign: TextAlign.center,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],

                // ─── MODE: AI POTENTIAL MATCH SELECTION ──────────────────
                if (_viewMode == 'match') ...[
                  // Back Navigation Button
                  TextButton.icon(
                    onPressed: _handleProceedWithoutMatch,
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: Text(_newSavedItem != null ? 'Back to Post Details' : 'Back to Lost & Found Directory'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF64748B),
                      padding: EdgeInsets.zero,
                    ),
                  ),
                  const SizedBox(height: 16),

                  Container(
                    padding: const EdgeInsets.all(28),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFD4C9B4)),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black12,
                          blurRadius: 16,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // AI Header Banner
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFBBF7D0)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color(0xFFDCFCE7),
                                ),
                                child: const Icon(Icons.auto_awesome, color: Color(0xFF16A34A), size: 24),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Text(
                                          'AI Visual Matching Results',
                                          style: TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF0F1F3D),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF16A34A),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: const Text(
                                            'ResNet50',
                                            style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Colors.white),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Our AI compared your uploaded photo against all ${_reportType == LostItemType.lost ? "Found" : "Lost"} items. Please check if any item matches yours:',
                                      style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Your Reported Item Summary Card
                        if (_newSavedItem != null)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: Row(
                              children: [
                                if (_newSavedItem!.images != null && _newSavedItem!.images!.isNotEmpty)
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: SizedBox(
                                      width: 50,
                                      height: 50,
                                      child: buildSafeImage(_newSavedItem!.images!.first, fit: BoxFit.cover),
                                    ),
                                  ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'YOUR REPORT: ${_newSavedItem!.title}',
                                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF0F1F3D)),
                                      ),
                                      Text(
                                        'Category: ${_newSavedItem!.category} · Location: ${_newSavedItem!.location}',
                                        style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDCFCE7),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'Saved (ID: ${_newSavedItem!.id})',
                                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF166534)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 20),

                        // AI Match Cards
                        ..._aiMatchResults.map((match) {
                          return Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFAF8F5),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: match.percentageNum >= 80 ? const Color(0xFF86EFAC) : const Color(0xFFD4C9B4),
                                width: match.percentageNum >= 80 ? 1.8 : 1.0,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (match.imageUrl != null && match.imageUrl!.isNotEmpty)
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: SizedBox(
                                      width: 85,
                                      height: 85,
                                      child: buildSafeImage(
                                        match.imageUrl!,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  )
                                else
                                  Container(
                                    width: 85,
                                    height: 85,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFE2E8F0),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(Icons.image_not_supported, color: Color(0xFF94A3B8)),
                                  ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: match.badgeBgColor,
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  match.percentageNum >= 80 ? Icons.check_circle : Icons.auto_awesome,
                                                  size: 13,
                                                  color: match.badgeColor,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  '${match.similarityPercentage} ${match.matchVerdict}',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w800,
                                                    color: match.badgeColor,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            'Rank #${match.rank}',
                                            style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8), fontWeight: FontWeight.w600),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        match.title,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF0F1F3D),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Category: ${match.category} · 📍 ${match.location}',
                                        style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
                                      ),
                                      if (match.dateReported.isNotEmpty)
                                        Text(
                                          '📅 Reported: ${match.dateReported}',
                                          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton(
                                  onPressed: () => _handleSelectAiMatch(match),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: widget.theme.primary,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                  ),
                                  child: const Text('Select Match', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                ),
                              ],
                            ),
                          );
                        }),

                        const SizedBox(height: 12),
                        const Divider(color: Color(0xFFF0EBE1)),
                        const SizedBox(height: 12),

                        // Proceed without match button
                        OutlinedButton(
                          onPressed: _handleProceedWithoutMatch,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF64748B),
                            side: const BorderSide(color: Color(0xFFD4C9B4)),
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                          ),
                          child: const Text('None of these match (Keep as Pending in Directory)'),
                        ),
                      ],
                    ),
                  ),
                ],

                // ─── MODE: ITEM DETAIL VIEW ───────────────────────────────
                if (_viewMode == 'detail' && _selectedItem != null) ...[
                  _buildDetailView(_selectedItem!),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

  Widget _buildDetailView(LostItem item) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Back Navigation Button
        TextButton.icon(
          onPressed: () => setState(() {
            _selectedItem = null;
            _viewMode = 'list';
          }),
          icon: const Icon(Icons.arrow_back, size: 16),
          label: const Text('Back to Lost & Found Directory'),
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF64748B),
            padding: EdgeInsets.zero,
          ),
        ),
        const SizedBox(height: 16),

        Container(
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFD4C9B4)),
            boxShadow: const [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 16,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top Badges Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: item.isLost ? const Color(0xFFFEE2E2) : const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.type.name.toUpperCase(),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: item.isLost ? const Color(0xFF991B1B) : const Color(0xFF166534),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.category,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _buildStatusBadge(item),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFAF8F5),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Text(
                          'ID: ${item.id}',
                          style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: Color(0xFF64748B)),
                        ),
                      ),
                      if (_canDeleteItem(item)) ...[
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () => _confirmDeleteItem(item),
                          icon: const Icon(Icons.delete_outline, size: 14, color: Color(0xFFDC2626)),
                          label: const Text('Delete Post', style: TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.bold)),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFFFCA5A5)),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Title
              Text(
                item.title,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F1F3D),
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 16),

              // Large Image Showcase
              if (item.images != null && item.images!.isNotEmpty && item.images!.first.isNotEmpty)
                Container(
                  constraints: const BoxConstraints(maxHeight: 340),
                  decoration: BoxDecoration(
                    color: const Color(0x0A0F1F3D),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Center(
                    child: buildSafeImage(
                      item.images!.first,
                      fit: BoxFit.contain,
                    ),
                  ),
                )
              else if (item.isLost)
                Container(
                  constraints: const BoxConstraints(maxHeight: 340),
                  decoration: BoxDecoration(
                    color: const Color(0x0A0F1F3D),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Center(
                    child: buildSafeImage(
                      kLostPlaceholderImageBase64,
                      fit: BoxFit.contain,
                    ),
                  ),
                )
              else
                Container(
                  height: 160,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF8F5),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          item.isLost ? Icons.search_off : Icons.check_circle_outline,
                          size: 48,
                          color: const Color(0xFF94A3B8),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'No photo uploaded for this item',
                          style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 20),

              // Metadata Information Grid
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF8F5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _buildDetailInfoTile(
                            icon: Icons.location_on_outlined,
                            label: 'LOCATION',
                            value: item.location,
                          ),
                        ),
                        Expanded(
                          child: _buildDetailInfoTile(
                            icon: Icons.calendar_today_outlined,
                            label: item.isLost ? 'DATE & TIME LOST' : 'DATE & TIME FOUND',
                            value: item.formattedDateTime,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Divider(height: 1, color: Color(0xFFE2E8F0)),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _buildDetailInfoTile(
                            icon: item.isAdminPost ? Icons.admin_panel_settings_rounded : Icons.person_outline,
                            label: 'REPORTED BY',
                            value: item.isAdminPost ? 'TAR UMT Administration' : item.author,
                          ),
                        ),
                        Expanded(
                          child: _buildDetailContactTile(item.isAdminPost ? 'admin@tarc.edu.my' : item.contact),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Description
              const Text(
                'ITEM DESCRIPTION',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF64748B),
                  letterSpacing: 0.5,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Text(
                  item.description.isNotEmpty ? item.description : 'No additional description provided.',
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: Color(0xFF334155),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // ─── ADMIN VIEW-ONLY OFFICIAL NOTICE OR LIFECYCLE STEPPER ───
              if (item.isAdminPost) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F3FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFDDD6FE), width: 1.2),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF7C3AED).withValues(alpha: 0.05),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEDE9FE),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(Icons.verified_user_rounded, color: Color(0xFF7C3AED), size: 24),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text(
                                      'Official Campus Announcement',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF4C1D95),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _buildAdminBadge(),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Published by Administration · Auto-expires in ${item.adminDaysRemaining} days',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF6D28D9)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE9D5FF)),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.mail_outline_rounded, size: 18, color: Color(0xFF7C3AED)),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Please contact admin@tarc.edu.my if this item belongs to you or for any inquiries.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF4C1D95),
                                  fontWeight: FontWeight.w700,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                // ─── STATE MACHINE PROGRESSION STEPPER ───
                _buildLifecycleStepper(item),

                // ─── Multi-Claimant & Privacy-Preserved Match Connections & "That's Mine" Entry ───
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: ApiService.getLostFoundItemMatches(
                    itemId: item.id,
                    userId: widget.user.id,
                  ),
                  builder: (context, matchSnap) {
                    final isAuthor = _isStrictAuthor(item);
                    final myCleanUid = widget.user.id.toLowerCase().replaceAll('student_', '').trim();

                    // Merge live API item matches with cached _userMatchRecords so previous and current matches are always clickable
                    final Map<String, Map<String, dynamic>> mergedMatchesMap = {};
                    for (final m in _userMatchRecords) {
                      final lId = (m['lost_item_id'] ?? '').toString().trim();
                      final fId = (m['found_item_id'] ?? '').toString().trim();
                      final mId = (m['match_id'] ?? '').toString().trim();
                      if (mId.isEmpty || (lId != item.id && fId != item.id)) continue;
                      final lostUid = (m['lost_user_id'] ?? '').toString().toLowerCase().replaceAll('student_', '').trim();
                      final foundUid = (m['found_user_id'] ?? '').toString().toLowerCase().replaceAll('student_', '').trim();
                      if (isAuthor || lostUid == myCleanUid || foundUid == myCleanUid) {
                        mergedMatchesMap[mId] = m;
                      }
                    }
                    for (final m in (matchSnap.data ?? [])) {
                      final mId = (m['match_id'] ?? '').toString().trim();
                      if (mId.isNotEmpty) {
                        mergedMatchesMap[mId] = m;
                      }
                    }
                    final matches = mergedMatchesMap.values.toList();

                    final hasUserClaimed = matches.any((m) {
                      final lostUid = (m['lost_user_id'] ?? '').toString().toLowerCase().replaceAll('student_', '').trim();
                      final foundUid = (m['found_user_id'] ?? '').toString().toLowerCase().replaceAll('student_', '').trim();
                      final mStatus = (m['match_status'] ?? '').toString().toLowerCase();
                      return (lostUid == myCleanUid || foundUid == myCleanUid) &&
                          !['unmatched', 'rejected', 'unlinked', 'dismissed'].contains(mStatus);
                    });

                    final itemStatusLower = item.status.toLowerCase();
                    final isCaseClosed = item.isClosed ||
                        ['closed', 'claimed', 'returned'].contains(itemStatusLower) ||
                        matches.any((m) => ['closed', 'claimed', 'returned'].contains((m['match_status'] ?? '').toString().toLowerCase()));

                    final isMatchedOrBeyond = [
                      'matched',
                      'pending claim',
                      'pending_claim',
                      'closed',
                      'claimed',
                      'returned'
                    ].contains(itemStatusLower);

                    String? closedProofImage = (item.proofImage != null && item.proofImage!.isNotEmpty) ? item.proofImage : null;
                    if (closedProofImage == null) {
                      for (final m in matches) {
                        final p = m['proof_image']?.toString() ?? '';
                        if (p.isNotEmpty) {
                          closedProofImage = p;
                          break;
                        }
                      }
                    }

                    LostItem? matchedCounterpart;
                    if (item.matchedItemId != null && item.matchedItemId!.isNotEmpty) {
                      matchedCounterpart = _activeItems.where((x) => x.id == item.matchedItemId).firstOrNull;
                    }
                    final isConfirmedCounterpartUser = (matchedCounterpart != null && _isStrictAuthor(matchedCounterpart)) ||
                        matches.any((m) {
                          final mStatus = (m['match_status'] ?? '').toString().toLowerCase();
                          final isWinningMatch = ['closed', 'claimed', 'returned', 'matched', 'pending claim', 'pending_claim'].contains(mStatus);
                          if (!isWinningMatch) return false;
                          final lostUid = (m['lost_user_id'] ?? '').toString().toLowerCase().replaceAll('student_', '').trim();
                          final foundUid = (m['found_user_id'] ?? '').toString().toLowerCase().replaceAll('student_', '').trim();
                          return lostUid == myCleanUid || foundUid == myCleanUid;
                        });
                    final canViewClosedProof = isAuthor || isConfirmedCounterpartUser;
                    final hasActiveMatches = matches.any((m) {
                      final st = (m['match_status'] ?? '').toString().toLowerCase();
                      return !['unmatched', 'rejected', 'unlinked', 'dismissed'].contains(st);
                    });

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // "That's Mine!" button for Potential Claimants
                        // Only disappears when status is Matched and forward, or if current user already claimed
                        if (item.isFound && !isAuthor && !isMatchedOrBeyond && !hasUserClaimed) ...[
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () => _handleThisIsMine(item),
                              icon: const Icon(Icons.front_hand_outlined, size: 20),
                              label: const Text(
                                'That\'s Mine! (Claim & Connect)',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0F1F3D),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                elevation: 2,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // Check Similar Items (AI Search) button for unmatched Lost items
                        if (item.isLost &&
                            isAuthor &&
                            !isCaseClosed &&
                            !isMatchedOrBeyond &&
                            !hasActiveMatches &&
                            (item.matchedItemId == null || item.matchedItemId!.isEmpty)) ...[
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () => _runAiMatchForExistingLostItem(item),
                              icon: const Icon(Icons.auto_awesome, size: 18),
                              label: const Text(
                                'Check Similar Items (AI Search)',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF16A34A),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                elevation: 2,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // When the case is closed, do NOT show Active Match Connection card —
                        // only show the "View Proof Image" button to the two related lost & found post users.
                        if (isCaseClosed) ...[
                          if (canViewClosedProof) ...[
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: () => _showClosedProofImageDialog(item, closedProofImage),
                                icon: const Icon(Icons.photo_library_outlined, size: 18),
                                label: const Text(
                                  'View Proof Image',
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF2563EB),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  elevation: 1,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                        ] else if (matches.isNotEmpty) ...[
                          // Active Match Connection(s) (only when case is NOT closed)
                          const SizedBox(height: 10),
                          if (isAuthor && matches.length > 1)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Row(
                                children: [
                                  const Icon(Icons.people_outline, size: 18, color: Color(0xFF0F1F3D)),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Potential Owner Inquiries (${matches.length})',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F1F3D),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          for (final matchMap in matches) ...[
                            _buildMatchConnectionCard(item, matchMap, isAuthor),
                            const SizedBox(height: 12),
                          ],
                          const SizedBox(height: 8),
                        ],
                      ],
                    );
                  },
                ),

                if (_canDeleteItem(item)) ...[
                  OutlinedButton.icon(
                    onPressed: () => _confirmDeleteItem(item),
                    icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFDC2626)),
                    label: const Text('Delete This Post', style: TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.bold)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0xFFFCA5A5)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showClosedProofImageDialog(LostItem item, String? initialProofImage) async {
    String? proofImg = (initialProofImage != null && initialProofImage.isNotEmpty) ? initialProofImage : item.proofImage;
    if (proofImg == null || proofImg.isEmpty) {
      final detail = await ApiService.getLostFoundMatchDetail(itemId: item.id, userId: widget.user.id);
      if (detail != null && detail['proof_image'] != null && detail['proof_image'].toString().isNotEmpty) {
        proofImg = detail['proof_image'].toString();
      }
    }
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: const [
                        Icon(Icons.verified_outlined, color: Color(0xFF2563EB), size: 22),
                        SizedBox(width: 8),
                        Text(
                          'Handover Proof Image',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF0F1F3D)),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () => Navigator.pop(ctx),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (proofImg != null && proofImg.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 360),
                      child: buildSafeImage(proofImg, fit: BoxFit.contain),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      children: const [
                        Icon(Icons.image_not_supported_outlined, size: 42, color: Color(0xFF94A3B8)),
                        SizedBox(height: 10),
                        Text(
                          'No proof image available for this closed record.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F1F3D),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Close', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMatchConnectionCard(LostItem item, Map<String, dynamic> matchMap, bool isAuthor) {
    final matchId = matchMap['match_id']?.toString() ?? 'M00000001';
    final matchStatus = matchMap['match_status']?.toString() ?? 'Potential';
    final statusLower = matchStatus.toLowerCase();
    final isExplicitUnmatched = statusLower == 'unmatched';
    final isUnlinked = ['unlinked', 'rejected', 'unmatched', 'dismissed'].contains(statusLower);
    final isClaimedOrClosed = ['closed', 'claimed', 'returned'].contains(statusLower) || item.isClosed;
    final isPendingClaim = statusLower.contains('claim');
    final hasProofSubmitted = (matchMap['proof_image'] != null && matchMap['proof_image'].toString().isNotEmpty) ||
        isPendingClaim ||
        isClaimedOrClosed;

    // Correctly resolve opposing item and title based on item type (Lost vs Found)
    final actualLostItemId = (matchMap['lost_item_id'] ?? (item.isLost ? item.id : ''))?.toString() ?? '';
    final actualFoundItemId = (matchMap['found_item_id'] ?? (item.isFound ? item.id : ''))?.toString() ?? '';
    final opposingItemId = item.isLost ? actualFoundItemId : actualLostItemId;
    final opposingTitle = item.isLost
        ? (matchMap['found_title']?.toString() ?? '')
        : (matchMap['lost_title']?.toString() ?? '');
    final claimantName = matchMap['lost_author']?.toString() ?? 'Student';
    final founderName = matchMap['found_author']?.toString() ?? 'Staff';

    void openMatchChat() {
      _markMatchChatNotifsRead(matchId);
      final other = _activeItems.where((x) => x.id == opposingItemId).firstOrNull;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (ctx) => LostFoundChatScreen(
            user: widget.user,
            theme: widget.theme,
            matchId: matchId,
            lostItemId: actualLostItemId,
            foundItemId: actualFoundItemId,
            currentItem: item,
            otherItem: other,
            onStatusChanged: _fetchItems,
          ),
        ),
      ).then((_) async {
        await _fetchItems();
        if (mounted && _selectedItem != null) {
          setState(() {
            _selectedItem = _activeItems.where((x) => x.id == _selectedItem!.id).firstOrNull;
          });
        }
      });
    }

    // Container appearance
    Color bgColor;
    Color borderColor;
    Color iconBgColor;
    Color iconColor;
    IconData headerIcon;

    if (isUnlinked) {
      bgColor = const Color(0xFFFEF2F2);
      borderColor = const Color(0xFFFECACA);
      iconBgColor = const Color(0xFFFEE2E2);
      iconColor = const Color(0xFFDC2626);
      headerIcon = Icons.link_off;
    } else if (isClaimedOrClosed) {
      bgColor = const Color(0xFFEFF6FF);
      borderColor = const Color(0xFFBFDBFE);
      iconBgColor = const Color(0xFFDBEAFE);
      iconColor = const Color(0xFF2563EB);
      headerIcon = Icons.verified_outlined;
    } else {
      bgColor = const Color(0xFFF0FDF4);
      borderColor = const Color(0xFFBBF7D0);
      iconBgColor = const Color(0xFFDCFCE7);
      iconColor = const Color(0xFF16A34A);
      headerIcon = Icons.handshake_outlined;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: openMatchChat,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 6, offset: const Offset(0, 2)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: iconBgColor,
                    ),
                    child: Icon(headerIcon, color: iconColor, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.isFound
                                    ? 'Active Match Connection · Claimant: $claimantName'
                                    : (isExplicitUnmatched
                                        ? 'Previous Match Connection (Unmatched)'
                                        : (isUnlinked
                                            ? 'Previous Match Connection (Unlinked)'
                                            : (isClaimedOrClosed ? 'Active Match Connection (Closed)' : 'Active Match Connection · Founder: $founderName'))),
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  color: isUnlinked
                                      ? const Color(0xFFDC2626)
                                      : (isClaimedOrClosed ? const Color(0xFF1E40AF) : const Color(0xFF166534)),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: isUnlinked
                                    ? const Color(0xFFFEE2E2)
                                    : (isClaimedOrClosed ? const Color(0xFFDBEAFE) : const Color(0xFFDCFCE7)),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                isExplicitUnmatched
                                    ? 'Unmatched'
                                    : (isUnlinked ? 'Unlinked' : (isClaimedOrClosed ? 'Closed' : matchStatus)),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: isUnlinked
                                      ? const Color(0xFFDC2626)
                                      : (isClaimedOrClosed ? const Color(0xFF1D4ED8) : const Color(0xFF166534)),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.isFound
                              ? (opposingTitle.isNotEmpty
                                  ? 'Reported lost "$opposingTitle"${opposingItemId.isNotEmpty ? ' (#$opposingItemId)' : ''} · Case #$matchId · Tap to view chatbox'
                                  : 'Match inquiry · Case #$matchId · Tap to view chatbox')
                              : (isExplicitUnmatched
                                  ? 'Match disconnected. Tap anywhere on this card to view previous chatbox history.'
                                  : (isUnlinked
                                      ? 'This connection was unlinked because item was confirmed with another claimant. Tap to view chat history.'
                                      : (isClaimedOrClosed
                                          ? 'Item successfully returned and claimed. Tap to view previous chatbox record.'
                                          : 'Linked with Found item "$opposingTitle" (Founder: $founderName). Tap to open chatbox and coordinate handover.'))),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isUnlinked
                                ? const Color(0xFF991B1B)
                                : (isClaimedOrClosed ? const Color(0xFF3B82F6) : const Color(0xFF15803D)),
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: borderColor),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (opposingItemId.isNotEmpty) ...[
                    OutlinedButton.icon(
                      onPressed: () async {
                        var other = _activeItems.where((x) => x.id == opposingItemId).firstOrNull;
                        if (other == null) {
                          try {
                            final list = await ApiService.getLostFoundItems(itemId: opposingItemId);
                            if (list.isNotEmpty) {
                              final matchMap = list.firstWhere(
                                (x) => x['item_id']?.toString() == opposingItemId,
                                orElse: () => list.first,
                              );
                              if (matchMap != null && matchMap['item_id']?.toString() == opposingItemId) {
                                other = LostItem.fromJson(matchMap as Map<String, dynamic>);
                              }
                            }
                          } catch (_) {}
                        }
                        if (other != null && mounted) {
                          setState(() => _selectedItem = other);
                        } else if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Viewing Item #$opposingItemId')),
                          );
                        }
                      },
                      icon: const Icon(Icons.open_in_new, size: 14),
                      label: Text(
                        item.isFound ? 'View Claim Post' : 'View Found Post',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: isClaimedOrClosed ? const Color(0xFF1D4ED8) : const Color(0xFF166534),
                        side: BorderSide(color: isClaimedOrClosed ? const Color(0xFF93C5FD) : const Color(0xFF86EFAC)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                    ),
                  ],
                  if (!hasProofSubmitted && !isUnlinked && !isClaimedOrClosed) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _handleUnmatchFromDetail(item, matchId),
                      icon: const Icon(Icons.link_off, size: 14, color: Color(0xFFDC2626)),
                      label: const Text('Unmatched', style: TextStyle(fontSize: 11.5, color: Color(0xFFDC2626), fontWeight: FontWeight.bold)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        side: const BorderSide(color: Color(0xFFFCA5A5)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: openMatchChat,
                      icon: const Icon(Icons.forum_outlined, size: 15),
                      label: Text(
                        isUnlinked
                            ? 'View Previous Chatbox'
                            : (isClaimedOrClosed
                                ? 'View Previous Chatbox'
                                : (item.isFound ? 'Open Chat with Claimant' : 'Open Match Chat & Handover')),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isUnlinked
                            ? const Color(0xFF94A3B8)
                            : (isClaimedOrClosed ? const Color(0xFF2563EB) : const Color(0xFF16A34A)),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailInfoTile({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: const Color(0xFF64748B)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF94A3B8),
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value.isNotEmpty ? value : '—',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F1F3D),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDetailContactTile(String contact) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.email_outlined, size: 18, color: Color(0xFF64748B)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'CONTACT EMAIL',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF94A3B8),
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(height: 2),
              InkWell(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: contact));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Email copied: $contact'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        contact.isNotEmpty ? contact : '—',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1E40AF),
                          decoration: TextDecoration.underline,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.copy, size: 12, color: Color(0xFF64748B)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLifecycleStepper(LostItem item) {
    int activeStep = 0;
    if (item.status == 'Potential Match' || item.status == 'Potential Owner Match') {
      activeStep = 1;
    } else if (item.status == 'Matched') {
      activeStep = 2;
    } else if (item.status == 'Pending Claim') {
      activeStep = 3;
    } else if (item.status == 'Closed' || item.status == 'Returned' || item.status == 'Found') {
      activeStep = 4;
    }

    final steps = [
      {'title': 'Reported', 'icon': Icons.edit_note},
      {'title': 'Potential', 'icon': Icons.auto_awesome},
      {'title': 'Matched', 'icon': Icons.handshake_outlined},
      {'title': 'Handover', 'icon': Icons.camera_alt_outlined},
      {'title': 'Closed', 'icon': Icons.check_circle_outline},
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: const [
              Text(
                'LIFECYCLE STATUS',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF94A3B8),
                  fontFamily: 'monospace',
                ),
              ),
              Text(
                '4-Stage Verification',
                style: TextStyle(fontSize: 10, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: List.generate(steps.length, (idx) {
              final isReached = idx <= activeStep;
              final isCurrent = idx == activeStep;
              final step = steps[idx];

              return Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isCurrent
                                  ? widget.theme.primary
                                  : isReached
                                      ? const Color(0xFF16A34A)
                                      : const Color(0xFFE2E8F0),
                            ),
                            child: Icon(
                              step['icon'] as IconData,
                              size: 14,
                              color: isReached ? Colors.white : const Color(0xFF94A3B8),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            step['title'] as String,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: isCurrent ? FontWeight.bold : FontWeight.w600,
                              color: isCurrent
                                  ? widget.theme.primary
                                  : isReached
                                      ? const Color(0xFF0F1F3D)
                                      : const Color(0xFF94A3B8),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (idx < steps.length - 1)
                      Container(
                        height: 2,
                        width: 14,
                        color: idx < activeStep ? const Color(0xFF16A34A) : const Color(0xFFE2E8F0),
                        margin: const EdgeInsets.only(bottom: 16),
                      ),
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
