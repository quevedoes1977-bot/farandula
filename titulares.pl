#!/usr/bin/perl
# Recoge titulares de farándula (solo título, medio, fecha y enlace) y escribe titulares.json
use strict; use warnings; use utf8;
use Encode qw(decode); use JSON::PP; use Time::Local qw(timegm);

my @FUENTES = (
  ['20minutos',     'España',      'https://www.20minutos.es/rss/gente/'],
  ['La Vanguardia', 'España',      'https://www.lavanguardia.com/rss/gente.xml'],
  ['El País',       'España',      'https://feeds.elpais.com/mrss-s/pages/ep/site/elpais.com/section/gente/portada'],
  ['Teleshow',      'Argentina',   'https://www.infobae.com/arc/outboundfeeds/rss/category/teleshow/'],
  ['Quién',         'México',      'https://www.quien.com/rss'],
  ['El Nuevo Día',  'Puerto Rico', 'https://www.elnuevodia.com/arc/outboundfeeds/rss/category/entretenimiento/?outputType=xml'],
);
# Temas que no encajan en una sección ligera
my $EXCLUIR = qr/suicid|asesin|homicid|abus[oa]|violaci|violad|agresi[oó]n sexual|pederast|menor(?:es)? de edad|tiroteo|cad[aá]ver|hor[oó]scopo|loter[ií]a/i;
my ($DIAS, $POR_FUENTE, $TOTAL) = (3, 12, 60);
my %MES; @MES{qw(jan feb mar apr may jun jul aug sep oct nov dec)} = 0..11;

sub zona { my $z = shift // ''; return 0 unless $z =~ /^([+-])(\d\d):?(\d\d)$/; return ($1 eq '-' ? -1 : 1) * ($2*3600 + $3*60) }
sub fecha {
  my $s = shift // '';
  if ($s =~ /(\d{1,2}) ([A-Za-z]{3})\w* (\d{4}) (\d\d):(\d\d)(?::(\d\d))?\s*(\S*)/ && exists $MES{lc $2}) {
    return eval { timegm($6||0,$5,$4,$1,$MES{lc $2},$3) - zona($7) };
  }
  if ($s =~ /(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)(?::(\d\d))?(?:\.\d+)?(\S*)/) {
    return eval { timegm($6||0,$5,$4,$3,$2-1,$1) - zona($7) };
  }
  return;
}
sub limpia {
  my $s = shift // '';
  $s =~ s/<!\[CDATA\[(.*?)\]\]>/$1/gs;
  for (1..2) {
    $s =~ s/&#x([0-9a-f]+);/chr hex $1/gie; $s =~ s/&#(\d+);/chr $1/ge;
    $s =~ s/&quot;/"/g; $s =~ s/&apos;/'/g; $s =~ s/&lt;/</g; $s =~ s/&gt;/>/g; $s =~ s/&nbsp;/ /g; $s =~ s/&amp;/&/g;
  }
  $s =~ s/<[^>]*>//g; $s =~ s/\s+/ /g; $s =~ s/^ | $//g;
  return $s;
}

my (@todo, %visto); my $ahora = time; my $bien = 0;
binmode STDERR, ':utf8';
for my $f (@FUENTES) {
  my ($medio, $pais, $url) = @$f;
  open(my $p, '-|', 'curl', '-sfL', '-m', '25', '-A', 'Mozilla/5.0 (compatible; lector RSS)', $url) or next;
  my $x = do { local $/; <$p> }; close $p;
  if (!defined $x || $x !~ /<item[ >]/) { print STDERR "$medio: sin datos\n"; next }
  $x = decode($x =~ /encoding=["']iso-8859-1/i ? 'iso-8859-1' : 'UTF-8', $x);
  my $n = 0;
  my @i;
  while ($x =~ /<item[ >](.*?)<\/item>/gs) {
    my $e = $1;
    my ($t) = $e =~ /<title[^>]*>(.*?)<\/title>/s; my ($l) = $e =~ /<link[^>]*>(.*?)<\/link>/s;
    my ($d) = $e =~ /<(?:pubDate|dc:date)[^>]*>(.*?)<\//s;
    ($t, $l, $d) = map { limpia($_) } $t, $l, $d;
    my $h = fecha($d);
    next unless length $t > 15 && $l =~ m{^https://[^\s"'<>]+$} && $h;
    next if $h > $ahora + 3600 || $h < $ahora - $DIAS*86400 || $t =~ $EXCLUIR;
    push @i, { t=>$t, u=>$l, m=>$medio, p=>$pais, f=>$h+0 };
  }
  for my $o (sort { $b->{f} <=> $a->{f} } @i) {
    next if $visto{lc $o->{t}}++; push @todo, $o; last if ++$n >= $POR_FUENTE;
  }
  $bien++; print STDERR "$medio: $n\n";
}
# Si casi todo falla, se conserva el archivo anterior
die "Muy pocos titulares; no se cambia nada\n" if $bien < 2 || @todo < 5;
@todo = sort { $b->{f} <=> $a->{f} || $a->{t} cmp $b->{t} } @todo;
splice @todo, $TOTAL if @todo > $TOTAL;
open(my $o, '>', 'titulares.json') or die $!;
print $o JSON::PP->new->utf8->canonical->encode({ actualizado => $ahora, noticias => \@todo });
close $o;
